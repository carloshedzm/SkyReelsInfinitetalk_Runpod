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
# Pero 42.5 GB no pasan el limite de 30 min de build de RunPod: ya lo
# comprobamos con la imagen anterior, donde 45 GB en una sola capa
# tardaban 26 min SOLO en exportarse. Los 30 GB de la version final si
# cabian.
#
# Por eso el modelo de difusion va en INT4 (11.34 GB en vez de 20.97),
# lo que deja el total en 32.9 GB. El esquema "convrot" es el mismo que
# usa Comfy-Org en su int8, asi que lo carga el UNETLoader normal.
#
# Si el INT4 diera problemas de calidad o no cargara, basta reconstruir
# con --build-arg MODELO_DIFUSION=... y la URL del int8 oficial.
ARG MODELO_DIFUSION=minimax_h3_ref2va_pruned_int4_convrot.safetensors
ARG REPO_DIFUSION=Merserk/MiniMax-H3-INT4-ConvRot
ARG RUTA_DIFUSION=

# Descarga en paralelo dentro de una sola capa: el tiempo total lo marca
# el archivo mas grande (15.7 GB) y no la suma de los cuatro.
RUN set -e; \
    D=/ComfyUI/models; \
    mkdir -p "$D/diffusion_models" "$D/text_encoders" "$D/vae"; \
    wget -q "https://huggingface.co/${REPO_DIFUSION}/resolve/main/${RUTA_DIFUSION}${MODELO_DIFUSION}" \
      -O "$D/diffusion_models/${MODELO_DIFUSION}" & p1=$!; \
    wget -q "https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors" \
      -O "$D/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors" & p2=$!; \
    wget -q "https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main/vae/minimax_h3_video_vae_fp16.safetensors" \
      -O "$D/vae/minimax_h3_video_vae_fp16.safetensors" & p3=$!; \
    wget -q "https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main/vae/minimax_h3_audio_vae_fp32.safetensors" \
      -O "$D/vae/minimax_h3_audio_vae_fp32.safetensors" & p4=$!; \
    for p in $p1 $p2 $p3 $p4; do wait "$p"; done; \
    ls -la "$D/diffusion_models" "$D/text_encoders" "$D/vae"

COPY . .
RUN chmod +x /entrypoint_h3.sh

# Comprobacion en tiempo de build: si la plantilla o el conversor no
# estuvieran donde el handler los busca, el fallo aparecerria en la primera
# generacion — despues de arrancar un worker y pagar por el.
RUN test -f /video_minimax_h3_r2v.json && \
    test -f /ui2api.py && \
    python -c "import ast; ast.parse(open('/handler_h3.py').read()); print('handler_h3.py OK')"

CMD ["/entrypoint_h3.sh"]
