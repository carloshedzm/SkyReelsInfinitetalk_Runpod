"""
Convierte un workflow en formato UI (el que exporta el boton "Export") al
formato API (el que acepta POST /prompt), que es el unico que entiende el
handler.

POR QUE ESTO EXISTE

Las plantillas oficiales de MiniMax H3 se publican en formato UI: una lista
de `nodes` con `widgets_values` posicionales y una lista de `links` aparte.
El formato API es otra cosa: un diccionario por id de nodo, donde cada
entrada tiene nombre y las conexiones son pares [id_origen, slot].

La traduccion entre uno y otro necesita saber COMO SE LLAMA cada widget, y
ese dato no esta en el JSON: solo esta el valor y su posicion. El nombre
vive en la definicion de la clase del nodo.

Por eso no se convierte a mano ni en tiempo de build: se le pregunta a
ComfyUI en marcha por /object_info, que devuelve la firma exacta de cada
nodo en la version instalada. Si manana cambia el orden de un widget, esto
sigue funcionando; una tabla escrita a mano no.
"""

import json
import urllib.request

# Nodos que solo existen para el humano que mira el grafo. Si se mandan a
# /prompt, ComfyUI se queja de que no sabe ejecutarlos.
DECORATIVOS = {"MarkdownNote", "Note", "Reroute"}

# Tipos que viajan por cable, nunca como widget. Todo lo demas (INT, FLOAT,
# STRING, BOOLEAN y los combos, que llegan como lista) se rellena por valor.
SOLO_CABLE = {
    "MODEL", "CLIP", "VAE", "CONDITIONING", "LATENT", "IMAGE", "MASK",
    "AUDIO", "VIDEO", "NOISE", "SAMPLER", "SIGMAS", "GUIDER", "CONTROL_NET",
}


def firmas(base_url):
    """Pide a ComfyUI la definicion de todos los nodos que tiene cargados."""
    with urllib.request.urlopen(f"{base_url}/object_info", timeout=120) as r:
        return json.load(r)


def nombres_de_widgets(definicion):
    """
    Devuelve los nombres de los campos que se rellenan por valor, en el
    mismo orden en que ComfyUI los pinta — que es el orden en que aparecen
    en `widgets_values`.

    El segundo valor de cada par dice si ese widget arrastra un companero
    oculto: los campos con `control_after_generate` (las semillas, tipico)
    ocupan DOS posiciones en widgets_values pero una sola en el API. Sin
    tenerlo en cuenta, todos los valores a partir de ahi se desplazan y el
    workflow sale mal armado sin dar error.
    """
    entrada = definicion.get("input", {})
    salida = []
    for grupo in ("required", "optional"):
        for nombre, spec in (entrada.get(grupo) or {}).items():
            tipo = spec[0] if isinstance(spec, (list, tuple)) and spec else spec
            # Un combo llega como lista de opciones en vez de como string.
            es_combo = isinstance(tipo, list)
            if not es_combo and tipo in SOLO_CABLE:
                continue
            opciones = (
                spec[1] if isinstance(spec, (list, tuple)) and len(spec) > 1 else {}
            )
            extra = bool(
                isinstance(opciones, dict) and opciones.get("control_after_generate")
            )
            salida.append((nombre, extra))
    return salida


def convertir(workflow_ui, base_url="http://127.0.0.1:8188"):
    info = firmas(base_url)
    nodos = workflow_ui.get("nodes", [])

    if any("definitions" in workflow_ui and workflow_ui["definitions"].get("subgraphs")
           for _ in [0]):
        # El i2v mete toda su logica en un subgrafo, que habria que aplanar
        # antes de convertir. El r2v es plano y por eso es el que usamos.
        raise ValueError(
            "Este workflow usa subgrafos y esta funcion no los aplana. "
            "Usa la plantilla r2v, que es plana."
        )

    # Los nodos apagados o en bypass se pintan pero no se ejecutan.
    vivos = {
        n["id"]: n
        for n in nodos
        if n.get("type") not in DECORATIVOS and n.get("mode", 0) not in (2, 4)
    }

    api = {}
    for nid, n in vivos.items():
        clase = n["type"]
        definicion = info.get(clase)
        if definicion is None:
            raise ValueError(
                f"ComfyUI no conoce el nodo '{clase}' (id {nid}). "
                "Falta un custom node o la version no es la esperada."
            )

        entradas = {}

        # 1) Valores literales, emparejando por posicion con la firma real.
        valores = list(n.get("widgets_values") or [])
        i = 0
        for nombre, arrastra_companero in nombres_de_widgets(definicion):
            if i >= len(valores):
                break
            entradas[nombre] = valores[i]
            i += 1 + (1 if arrastra_companero else 0)

        # 2) Conexiones. Van despues a proposito: si un campo esta cableado,
        #    el cable manda y debe pisar cualquier valor que hubiera quedado.
        for ranura in n.get("inputs") or []:
            if ranura.get("link") is None:
                continue
            enlace = next(
                (l for l in workflow_ui.get("links", []) if _id_enlace(l) == ranura["link"]),
                None,
            )
            if enlace is None:
                continue
            origen, slot = _origen(enlace)
            if origen not in vivos:
                raise ValueError(
                    f"El nodo {nid} ({clase}) se alimenta del nodo {origen}, "
                    "que esta apagado o no existe."
                )
            entradas[ranura["name"]] = [str(origen), slot]

        api[str(nid)] = {"class_type": clase, "inputs": entradas}

    return api


def _id_enlace(l):
    return l[0] if isinstance(l, list) else l.get("id")


def _origen(l):
    if isinstance(l, list):
        return l[1], l[2]
    return l.get("origin_id"), l.get("origin_slot")


if __name__ == "__main__":
    import sys

    origen, destino = sys.argv[1], sys.argv[2]
    base = sys.argv[3] if len(sys.argv) > 3 else "http://127.0.0.1:8188"
    with open(origen, encoding="utf-8") as f:
        ui = json.load(f)
    api = convertir(ui, base)
    with open(destino, "w", encoding="utf-8") as f:
        json.dump(api, f, indent=2)
    print(f"{origen} -> {destino}: {len(api)} nodos")
