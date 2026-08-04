# MiniMax H3 — endpoint propio, separado del de InfiniteTalk.
#
# POR QUE UNA IMAGEN APARTE Y NO UN ANADIDO A LA EXISTENTE
#
# La imagen de InfiniteTalk fija ComfyUI y todos sus custom nodes al
# 2026-01-29. Ese pin no es capricho: las versiones posteriores rechazan las
# rutas absolutas que el handler le pasa a LoadImage/LoadAudio, y por eso
# el endpoint de 720P devolvia HTTP 400.
#
# H3 exige ComfyUI 0.30.0 (agosto 2026). Las dos exigencias son
# incompatibles en la misma imagen, asi que va en la suya.
#
# LO BUENO: H3 es NATIVO de ComfyUI. No necesita ni un solo custom node,
# asi que aqui no hay ocho clonaciones de repos como en la otra imagen.
# Menos superficie para romperse y build mucho mas corto.

FROM wlsdml1114/engui_genai-base_blackwell:1.1 as runtime

RUN apt-get update && apt-get install -y wget && rm -rf /var/lib/apt/lists/*
RUN pip install -U "huggingface_hub[hf_transfer]"
RUN pip install runpod websocket-client librosa

WORKDIR /

# Pin al dia en que se publico H3. Reproducible, pero moderno: sin pin,
# un build futuro traeria una version distinta y no sabriamos por que
# cambio el resultado.
RUN git clone https://github.com/comfyanonymous/ComfyUI.git && \
    cd /ComfyUI && \
    SHA=$(git rev-list -1 --before='2026-08-04' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    python -c "import tomllib,sys; v=tomllib.load(open('pyproject.toml','rb'))['project']['version']; print('ComfyUI', v); sys.exit(0 if tuple(map(int,v.split('.')))>=(0,30,0) else 1)" && \
    pip install -r requirements.txt

# QUE PESOS SE BAJAN
#
# La plantilla oficial de ComfyUI pide 42.5 GB:
#   ref2va_pruned_int8_convrot   20.97 GB
#   qwen3vl_32b ... nvfp4_awq    15.69 GB
#   video_vae_fp16                5.21 GB
#   audio_vae_fp32                0.61 GB
#
# LOS PESOS NO VAN DENTRO DE LA IMAGEN
#
# Antes se bajaban aqui, en tiempo de build. Eso metia 32.9 GB en la
# imagen y el build no llegaba a terminar dentro del limite de 30 minutos
# que impone RunPod. Es el mismo muro contra el que chocamos cuatro veces
# con la imagen de InfiniteTalk, donde la unica salida real fue quitar
# peso en vez de reorganizar capas.
#
# Ahora los baja `entrypoint_h3.sh` la primera vez que arranca un worker,
# comprobando antes si ya estan. Consecuencias:
#
#   - El build pasa de ~30 min a unos pocos: solo ComfyUI y sus
#     dependencias. Y si algo falla, se ve en minutos y no en media hora.
#   - El primer arranque de cada worker tarda mas, porque descarga.
#     FlashBoot lo amortigua: congela el proceso ya cargado en vez de
#     matarlo, asi que el segundo arranque se salta la descarga.
#   - Para quitar tambien esa primera espera habria que montar un network
#     volume y bajarlos una sola vez. Queda como mejora, no como
#     requisito.

COPY . .
RUN chmod +x /entrypoint_h3.sh

# Comprobacion en tiempo de build: si la plantilla o el conversor no
# estuvieran donde el handler los busca, el fallo aparecerria en la primera
# generacion — despues de arrancar un worker y pagar por el.
RUN test -f /video_minimax_h3_r2v.json && \
    test -f /ui2api.py && \
    python -c "import ast; ast.parse(open('/handler_h3.py').read()); print('handler_h3.py OK')"

CMD ["/entrypoint_h3.sh"]
