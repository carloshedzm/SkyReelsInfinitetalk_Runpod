#!/bin/bash
set -e

# SageAttention NO se activa por defecto aqui.
#
# La imagen base la trae compilada y el entrypoint de InfiniteTalk la usa,
# pero ese flag la impone a TODOS los modelos. H3 es nativo de ComfyUI y
# usa su propia atencion; forzar sage sobre un modelo que no la contempla
# es una fuente de fallos raros que costaria mucho diagnosticar.
#
# Si mas adelante se comprueba que H3 va mejor con ella, basta arrancar el
# endpoint con SAGE=1 en las variables de entorno.
EXTRA=""
if [ "${SAGE:-0}" = "1" ]; then
    EXTRA="--use-sage-attention"
    echo "SageAttention activada por variable de entorno"
fi

# ── Pesos ───────────────────────────────────────────────────────────
# Se bajan aqui y no en el Dockerfile porque 32.9 GB dentro de la imagen
# hacen que el build supere el limite de 30 minutos de RunPod.
#
# Si existe un network volume montado, se usa como destino: asi se bajan
# una sola vez para todos los workers, en vez de una vez por worker.
if [ -d /runpod-volume ]; then
    RAIZ=/runpod-volume/models
    mkdir -p "$RAIZ"
    # ComfyUI busca en su propia carpeta, asi que se enlaza.
    for sub in diffusion_models text_encoders vae; do
        mkdir -p "$RAIZ/$sub"
        rm -rf "/ComfyUI/models/$sub"
        ln -s "$RAIZ/$sub" "/ComfyUI/models/$sub"
    done
    echo "Usando network volume para los pesos"
else
    RAIZ=/ComfyUI/models
    echo "Sin network volume: los pesos se bajan a este worker"
fi

MODELO="${MODELO_DIFUSION:-minimax_h3_ref2va_pruned_int4_convrot.safetensors}"
REPO="${REPO_DIFUSION:-Merserk/MiniMax-H3-INT4-ConvRot}"
CO=https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main

# "ruta<TAB>url" — se descarga solo lo que falte.
DESCARGAS="
diffusion_models/$MODELO|https://huggingface.co/$REPO/resolve/main/$MODELO
text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors|$CO/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors
vae/minimax_h3_video_vae_fp16.safetensors|$CO/vae/minimax_h3_video_vae_fp16.safetensors
vae/minimax_h3_audio_vae_fp32.safetensors|$CO/vae/minimax_h3_audio_vae_fp32.safetensors
"

pids=""
for linea in $DESCARGAS; do
    [ -z "$linea" ] && continue
    destino="$RAIZ/${linea%%|*}"
    url="${linea#*|}"
    mkdir -p "$(dirname "$destino")"
    if [ -s "$destino" ]; then
        echo "ya esta: $(basename "$destino")"
        continue
    fi
    # A un temporal y luego mv: si el worker muere a media descarga, un
    # archivo truncado se daria por bueno en el siguiente arranque y
    # ComfyUI fallaria al cargarlo con un error que no menciona la causa.
    echo "descargando $(basename "$destino")..."
    ( wget -q "$url" -O "$destino.parcial" && mv "$destino.parcial" "$destino" ) &
    pids="$pids $!"
done

for p in $pids; do
    if ! wait "$p"; then
        echo "Error: fallo la descarga de un modelo"
        exit 1
    fi
done
echo "Pesos listos:"
du -sh "$RAIZ"/* 2>/dev/null

echo "Arrancando ComfyUI..."
python /ComfyUI/main.py --listen $EXTRA &

# H3 son 33 GB de pesos: el arranque en frio tarda bastante mas que el de
# InfiniteTalk, y 2 minutos se quedaban cortos.
echo "Esperando a que ComfyUI responda..."
max_wait=300
wait_count=0
while [ $wait_count -lt $max_wait ]; do
    if curl -s http://127.0.0.1:8188/ > /dev/null 2>&1; then
        echo "ComfyUI listo tras ${wait_count}s"
        break
    fi
    sleep 2
    wait_count=$((wait_count + 2))
done

if [ $wait_count -ge $max_wait ]; then
    echo "Error: ComfyUI no arranco en $max_wait segundos"
    exit 1
fi

echo "Arrancando el handler de MiniMax H3..."
exec python handler_h3.py
