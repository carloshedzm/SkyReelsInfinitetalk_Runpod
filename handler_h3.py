"""
Handler de MiniMax H3.

Va aparte del de InfiniteTalk a proposito. Aquel tiene 718 lineas para
cosas que aqui no existen: multi-persona, el LoRA de destilacion, el
calculo de frames desde la duracion del audio, dos bases de resolucion.
Meter H3 ahi seria anadir ramas a un archivo que ya es dificil de seguir,
y ademas viven en imagenes distintas, asi que no comparten nada.

QUE HACE H3 QUE NO HACE INFINITETALK

InfiniteTalk dobla: coge una cara y le pega un audio. H3 genera video Y
audio en la misma pasada, a partir de referencias. Puede recibir hasta 3
imagenes, audio y video de referencia, y en el prompt se las nombra como
<Picture 1>, <Audio 1>, etc.

Por eso aqui el audio es OPCIONAL: sin el, H3 se inventa la voz; con el,
la usa como referencia.
"""

import base64
import binascii
import json
import logging
import os
import shutil
import uuid

import librosa
import runpod
import urllib.error
import urllib.parse
import urllib.request
import websocket

from ui2api import convertir

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

server_address = "127.0.0.1"
client_id = str(uuid.uuid4())
BASE = f"http://{server_address}:8188"

PLANTILLA_UI = "/video_minimax_h3_r2v.json"

# Ids de nodo de la plantilla r2v. Se conservan al convertir a formato API
# porque ui2api indexa por el id original, asi que se pueden fijar aqui.
N_PROMPT = "138"  # PrimitiveStringMultiline
N_IMAGEN_1 = "137"  # LoadImage  -> ref_image_0
N_IMAGEN_2 = "139"  # LoadImage  -> ref_image_1
N_H3 = "136"  # MiniMaxH3ReferenceToVideo
N_PASOS = "124"  # BasicScheduler
N_SEGUNDOS = "132"  # PrimitiveFloat, duracion en segundos
N_SEED = "129"  # RandomNoise
N_RESOLUCION = "115"  # ResolutionSelector
N_AUDIO = "900"  # LoadAudio que anadimos nosotros; la plantilla no lo trae

# H3 genera entre 5 y 15 segundos. Fuera de ahi el nodo falla o el
# resultado se degrada, asi que recortamos antes de mandarlo.
SEG_MIN, SEG_MAX = 5.0, 15.0

LAST_EXECUTION_ERROR = ""

# El workflow en formato API se calcula una vez y se reutiliza: la
# conversion pide /object_info, que son varios MB, y en un worker caliente
# se llamaria en cada trabajo sin necesidad.
_API_CACHE = None


def plantilla_api():
    global _API_CACHE
    if _API_CACHE is None:
        with open(PLANTILLA_UI, encoding="utf-8") as f:
            _API_CACHE = convertir(json.load(f), BASE)
        logger.info(f"Plantilla convertida a formato API: {len(_API_CACHE)} nodos")
    return json.loads(json.dumps(_API_CACHE))  # copia, para no ensuciar la cache


def aspecto_mas_parecido(proporcion):
    """
    Elige la opcion de `aspect_ratio` mas cercana a la proporcion dada,
    leyendo la lista que declara el propio nodo.

    Las opciones vienen etiquetadas como "16:9 (Widescreen)", asi que se
    extrae el "16:9" y se compara numericamente. Se hace asi, y no con una
    tabla fija, porque esos textos son de ComfyUI y pueden cambiar: una
    constante equivocada aqui no daria error, solo un video con la
    proporcion mal.
    """
    try:
        with urllib.request.urlopen(f"{BASE}/object_info/ResolutionSelector", timeout=60) as r:
            info = json.load(r)
    except Exception as e:
        logger.warning(f"no se pudo leer las opciones de aspecto: {e}")
        return None

    definicion = info.get("ResolutionSelector") or next(iter(info.values()), {})
    entrada = (definicion.get("input") or {}).get("required") or {}
    spec = entrada.get("aspect_ratio")
    opciones = spec[0] if isinstance(spec, (list, tuple)) and spec else None
    if not isinstance(opciones, list):
        return None

    mejor, distancia_mejor = None, None
    for opcion in opciones:
        try:
            w, h = str(opcion).split(" ")[0].split(":")
            candidata = float(w) / float(h)
        except (ValueError, ZeroDivisionError):
            continue
        # Se compara en logaritmo: si no, 16:9 frente a 9:16 quedan a
        # distancias muy distintas del cuadrado segun por que lado se mire.
        import math

        d = abs(math.log(candidata) - math.log(proporcion))
        if distancia_mejor is None or d < distancia_mejor:
            mejor, distancia_mejor = opcion, d
    return mejor


def guardar_base64(dato, destino):
    """Guarda base64 en disco. Acepta con y sin prefijo data:."""
    if not dato:
        return None
    if dato.startswith("data:"):
        coma = dato.find(",")
        if coma >= 0:
            dato = dato[coma + 1 :]
    try:
        with open(destino, "wb") as f:
            f.write(base64.b64decode(dato))
    except (binascii.Error, ValueError) as e:
        raise ValueError(f"El base64 de {os.path.basename(destino)} no es valido: {e}")
    return destino


def queue_prompt(prompt):
    data = json.dumps({"prompt": prompt, "client_id": client_id}).encode("utf-8")
    req = urllib.request.Request(f"{BASE}/prompt", data=data)
    req.add_header("Content-Type", "application/json")
    try:
        return json.loads(urllib.request.urlopen(req).read())
    except urllib.error.HTTPError as e:
        # ComfyUI dice en el cuerpo QUE nodo rechaza y por que. Sin esto,
        # el llamante solo ve "HTTP Error 400: Bad Request".
        cuerpo = ""
        try:
            cuerpo = e.read().decode("utf-8")
        except Exception:
            pass
        logger.error(f"ComfyUI /prompt {e.code}: {cuerpo}")
        raise Exception(f"ComfyUI /prompt {e.code}: {cuerpo[:800]}")


def esperar_y_recoger(ws, prompt):
    global LAST_EXECUTION_ERROR
    LAST_EXECUTION_ERROR = ""
    prompt_id = queue_prompt(prompt)["prompt_id"]
    logger.info(f"Ejecutando: {prompt_id}")

    while True:
        out = ws.recv()
        if not isinstance(out, str):
            continue
        m = json.loads(out)
        if m["type"] == "executing":
            d = m["data"]
            if d["node"] is not None:
                logger.info(f"nodo {d['node']}")
            if d["node"] is None and d["prompt_id"] == prompt_id:
                break

    history = json.loads(
        urllib.request.urlopen(f"{BASE}/history/{prompt_id}").read()
    )[prompt_id]

    for msg in history.get("status", {}).get("messages", []):
        if msg and msg[0] == "execution_error" and len(msg) > 1:
            ex = msg[1] or {}
            LAST_EXECUTION_ERROR = (
                f"node {ex.get('node_id')} {ex.get('node_type')}: "
                f"{str(ex.get('exception_message', ''))[:600]}"
            )
            logger.error(f"execution_error: {LAST_EXECUTION_ERROR}")

    # SaveVideo (nodo nativo) no publica bajo "gifs" como los de
    # VideoHelperSuite, que es lo que busca el handler de InfiniteTalk.
    # Miramos las tres claves posibles para no depender de cual use.
    for node_id, salida in history["outputs"].items():
        for clave in ("videos", "gifs", "images"):
            for item in salida.get(clave) or []:
                ruta = item.get("fullpath")
                if not ruta:
                    ruta = os.path.join(
                        "/ComfyUI/output", item.get("subfolder", ""), item["filename"]
                    )
                if os.path.exists(ruta):
                    logger.info(f"video en nodo {node_id}: {ruta}")
                    return ruta
    return None


def _handler_impl(job):
    ji = job.get("input", {})
    tmp = f"/tmp/h3_{uuid.uuid4().hex[:8]}"
    os.makedirs(tmp, exist_ok=True)
    entrada = "/ComfyUI/input"
    os.makedirs(entrada, exist_ok=True)

    # Todo lo que este trabajo deje en disco, para borrarlo al terminar.
    # Un worker caliente atiende trabajos indefinidamente: sin esto, cada
    # generacion deja su foto, su audio y su video, y el disco se llena
    # varias generaciones despues. El fallo aparecerria lejos de su causa.
    basura = []

    try:
        wf = plantilla_api()

        # --- imagenes de referencia -------------------------------------
        imagenes = ji.get("images_base64") or []
        if ji.get("image_base64"):
            imagenes = [ji["image_base64"]] + list(imagenes)
        if not imagenes:
            return {"error": "Falta image_base64 (al menos una imagen de referencia)."}

        rutas = []
        for i, b64 in enumerate(imagenes[:2]):
            # Los archivos van al directorio de entrada de ComfyUI y se
            # referencian por NOMBRE, no por ruta absoluta. Las versiones
            # nuevas rechazan rutas fuera de ese directorio: es exactamente
            # el fallo que dejaba el endpoint de 720P en HTTP 400.
            nombre = f"ref_{uuid.uuid4().hex[:8]}_{i}.png"
            basura.append(guardar_base64(b64, os.path.join(entrada, nombre)))
            rutas.append(nombre)

        wf[N_IMAGEN_1]["inputs"]["image"] = rutas[0]
        if len(rutas) > 1:
            wf[N_IMAGEN_2]["inputs"]["image"] = rutas[1]
        else:
            # Con una sola imagen hay que quitar el segundo LoadImage Y la
            # entrada que lo consume. Dejar la entrada apuntando a un nodo
            # borrado hace que ComfyUI rechace el workflow entero.
            wf.pop(N_IMAGEN_2, None)
            for clave in list(wf[N_H3]["inputs"]):
                v = wf[N_H3]["inputs"][clave]
                if isinstance(v, list) and str(v[0]) == N_IMAGEN_2:
                    wf[N_H3]["inputs"].pop(clave)

        # --- audio de referencia (opcional) ------------------------------
        segundos = None
        if ji.get("wav_base64"):
            nombre = f"ref_{uuid.uuid4().hex[:8]}.wav"
            ruta = guardar_base64(ji["wav_base64"], os.path.join(entrada, nombre))
            basura.append(ruta)
            wf[N_AUDIO] = {"class_type": "LoadAudio", "inputs": {"audio": nombre}}
            wf[N_H3]["inputs"]["ref_audios.ref_audio_0"] = [N_AUDIO, 0]
            try:
                segundos = librosa.get_duration(path=ruta)
                logger.info(f"audio de {segundos:.2f} s")
            except Exception as e:
                logger.warning(f"no se pudo medir el audio: {e}")

        # --- duracion ----------------------------------------------------
        # Si hay audio, manda su duracion: un video mas corto lo cortaria y
        # uno mas largo dejaria silencio al final.
        if ji.get("duracion") is not None:
            segundos = float(ji["duracion"])
        if segundos is None:
            segundos = 5.0
        recortado = max(SEG_MIN, min(SEG_MAX, segundos))
        if abs(recortado - segundos) > 0.01:
            logger.warning(
                f"duracion {segundos:.2f}s fuera del rango de H3, ajustada a {recortado}s"
            )
        wf[N_SEGUNDOS]["inputs"]["value"] = recortado

        # --- prompt y ajustes --------------------------------------------
        wf[N_PROMPT]["inputs"]["value"] = ji.get("prompt") or (
            "A person talking naturally, using <Picture 1> as the reference."
        )
        if "steps" in ji:
            wf[N_PASOS]["inputs"]["steps"] = int(ji["steps"])
        if "seed" in ji:
            wf[N_SEED]["inputs"]["noise_seed"] = int(ji["seed"])
        if "megapixels" in ji:
            wf[N_RESOLUCION]["inputs"]["megapixels"] = float(ji["megapixels"])

        # El aspecto se elige contra la lista real del nodo, no contra una
        # tabla escrita a mano. Si manana ComfyUI anade o renombra opciones,
        # esto sigue acertando; una constante en el cliente, no.
        if ji.get("origen_w") and ji.get("origen_h"):
            elegido = aspecto_mas_parecido(
                float(ji["origen_w"]) / float(ji["origen_h"])
            )
            if elegido:
                wf[N_RESOLUCION]["inputs"]["aspect_ratio"] = elegido
                logger.info(f"aspecto elegido: {elegido}")
        elif ji.get("aspect"):
            wf[N_RESOLUCION]["inputs"]["aspect_ratio"] = str(ji["aspect"])

        # --- ejecutar -----------------------------------------------------
        ws = websocket.WebSocket()
        ws.connect(f"ws://{server_address}:8188/ws?clientId={client_id}")
        try:
            ruta_video = esperar_y_recoger(ws, wf)
        finally:
            ws.close()

        if not ruta_video:
            return {
                "error": LAST_EXECUTION_ERROR
                or "ComfyUI termino sin producir video y sin reportar error."
            }

        basura.append(ruta_video)
        with open(ruta_video, "rb") as f:
            return {
                "video": base64.b64encode(f.read()).decode("utf-8"),
                "segundos": recortado,
            }

    finally:
        shutil.rmtree(tmp, ignore_errors=True)
        # El video ya viaja en base64 dentro de la respuesta, asi que la
        # copia en disco no le sirve a nadie. Se borra despues de leerla,
        # no antes: si la lectura fallara, el error importa mas que el
        # espacio.
        for ruta in basura:
            try:
                if ruta and os.path.exists(ruta):
                    os.remove(ruta)
            except OSError as e:
                logger.warning(f"no se pudo borrar {ruta}: {e}")


def handler(job):
    try:
        return _handler_impl(job)
    except Exception as e:
        logger.exception("fallo en el handler")
        # refresh_worker descarta el contenedor: si ComfyUI se quedo en mal
        # estado (tipico tras un OOM), el siguiente trabajo fallaria igual
        # en un worker reutilizado.
        return {"error": str(e), "refresh_worker": True}


# Sin guardar bajo `if __name__ == "__main__"` a proposito: RunPod escanea
# el repo buscando esta llamada al margen izquierdo, y con el guard no la
# encuentra — avisa de que el handler no existe. Ademas es como esta en
# handler.py, asi que tampoco conviene desviarse.
runpod.serverless.start({"handler": handler})
