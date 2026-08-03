# Use specific version of nvidia cuda image
FROM wlsdml1114/engui_genai-base_blackwell:1.1 as runtime

# wget 설치 (URL 다운로드를 위해)
RUN apt-get update && apt-get install -y wget && rm -rf /var/lib/apt/lists/*

RUN pip install -U "huggingface_hub[hf_transfer]"
RUN pip install runpod websocket-client librosa

WORKDIR /

RUN git clone https://github.com/comfyanonymous/ComfyUI.git && \
    cd /ComfyUI && \
    SHA=$(git rev-list -1 --before='2026-01-29' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/Comfy-Org/ComfyUI-Manager.git && \
    cd ComfyUI-Manager && \
    SHA=$(git rev-list -1 --before='2026-01-29' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/city96/ComfyUI-GGUF && \
    cd ComfyUI-GGUF && \
    SHA=$(git rev-list -1 --before='2026-01-29' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/kijai/ComfyUI-KJNodes && \
    cd ComfyUI-KJNodes && \
    SHA=$(git rev-list -1 --before='2026-01-29' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite && \
    cd ComfyUI-VideoHelperSuite && \
    SHA=$(git rev-list -1 --before='2026-01-29' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    pip install -r requirements.txt
    
RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/orssorbit/ComfyUI-wanBlockswap

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/kijai/ComfyUI-MelBandRoFormer && \
    cd ComfyUI-MelBandRoFormer && \
    SHA=$(git rev-list -1 --before='2026-01-29' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/kijai/ComfyUI-WanVideoWrapper && \
    cd ComfyUI-WanVideoWrapper && \
    SHA=$(git rev-list -1 --before='2026-01-29' HEAD) && \
    test -n "$SHA" && \
    git checkout "$SHA" && \
    git log -1 --format='PIN %h %ad' --date=short && \
    pip install -r requirements.txt


# RUN wget -q https://huggingface.co/Kijai/WanVideo_comfy_GGUF/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk_Single_Q8.gguf -O /ComfyUI/models/diffusion_models/Wan2_1-InfiniteTalk_Single_Q8.gguf
# RUN wget -q https://huggingface.co/Kijai/WanVideo_comfy_GGUF/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk_Multi_Q8.gguf -O /ComfyUI/models/diffusion_models/Wan2_1-InfiniteTalk_Multi_Q8.gguf
# RUN wget -q https://huggingface.co/city96/Wan2.1-I2V-14B-480P-gguf/resolve/main/wan2.1-i2v-14b-480p-Q8_0.gguf -O /ComfyUI/models/diffusion_models/wan2.1-i2v-14b-480p-Q8_0.gguf

# Descarga de modelos en PARALELO.
# Secuencialmente son ~45 GB en fila india y el build supera el limite de
# 30 minutos que impone RunPod. Lanzandolas a la vez, el tiempo total lo
# marca el archivo mas grande en lugar de la suma. Ademas queda una sola
# capa, lo que reduce tambien el tiempo de exportacion.
# Esta imagen lleva SOLO la base de 720P.
#
# Con las dos bases (480P + 720P) son 45.8 GB y el build supera los 30
# minutos que da RunPod: cada base va en su propia capa para que la
# exportacion sea rapida, pero eso obliga a descargarlas en serie.
# Como el endpoint de 480p ya existe aparte, aqui sobra esa base.
#
# Descarga de modelos: paralelo DENTRO de cada bloque, varias capas.
#
# Con las nueve en un unico RUN la descarga es rapida pero la capa
# resultante (~45 GB) tarda 26 min en exportarse y el build supera el
# limite de 30 min de RunPod. Con nueve RUN separados pasa lo contrario:
# export rapido pero descarga secuencial de 25 min.
#
# Repartiendo en varias capas se consiguen las dos cosas: cada base de
# 15.8 GB va en la suya y el resto agrupado, con paralelismo interno.

RUN set -e; \
    wget -q "https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/Wan2_1-I2V-14B-720P_fp8_e4m3fn.safetensors" -O "/ComfyUI/models/diffusion_models/Wan2_1-I2V-14B-720P_fp8_e4m3fn.safetensors"

RUN set -e; \
    wget -q "https://huggingface.co/Kijai/WanVideo_comfy_fp8_scaled/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk-Single_fp8_e4m3fn_scaled_KJ.safetensors" -O "/ComfyUI/models/diffusion_models/Wan2_1-InfiniteTalk-Single_fp8_e4m3fn_scaled_KJ.safetensors" & p1=$!; \
    wget -q "https://huggingface.co/Kijai/WanVideo_comfy_fp8_scaled/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk-Multi_fp8_e4m3fn_scaled_KJ.safetensors" -O "/ComfyUI/models/diffusion_models/Wan2_1-InfiniteTalk-Multi_fp8_e4m3fn_scaled_KJ.safetensors" & p2=$!; \
    wget -q "https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/Lightx2v/lightx2v_I2V_14B_480p_cfg_step_distill_rank64_bf16.safetensors" -O "/ComfyUI/models/loras/lightx2v_I2V_14B_480p_cfg_step_distill_rank64_bf16.safetensors" & p3=$!; \
    wget -q "https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/Wan2_1_VAE_bf16.safetensors" -O "/ComfyUI/models/vae/Wan2_1_VAE_bf16.safetensors" & p4=$!; \
    wget -q "https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/umt5-xxl-enc-fp8_e4m3fn.safetensors" -O "/ComfyUI/models/text_encoders/umt5-xxl-enc-fp8_e4m3fn.safetensors" & p5=$!; \
    wget -q "https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/clip_vision/clip_vision_h.safetensors" -O "/ComfyUI/models/clip_vision/clip_vision_h.safetensors" & p6=$!; \
    wget -q "https://huggingface.co/Kijai/MelBandRoFormer_comfy/resolve/main/MelBandRoformer_fp16.safetensors" -O "/ComfyUI/models/diffusion_models/MelBandRoformer_fp16.safetensors" & p7=$!; \
    for p in $p1 $p2 $p3 $p4 $p5 $p6 $p7; do wait "$p"; done


# Base de 720P: mismo Wan2.1 I2V 14B pero entrenado a esa resolucion.
# El adaptador de InfiniteTalk (nodo 120) es el mismo para ambas bases,
# asi que el handler puede elegir una u otra sin cambiar nada mas.



COPY . .
RUN chmod +x /entrypoint.sh

CMD ["/entrypoint.sh"]