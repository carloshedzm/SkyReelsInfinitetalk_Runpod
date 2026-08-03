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
