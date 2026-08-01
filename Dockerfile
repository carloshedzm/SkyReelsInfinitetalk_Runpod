# Use specific version of nvidia cuda image
FROM wlsdml1114/engui_genai-base_blackwell:1.1 as runtime

# wget 설치 (URL 다운로드를 위해)
RUN apt-get update && apt-get install -y wget && rm -rf /var/lib/apt/lists/*

RUN pip install -U "huggingface_hub[hf_transfer]"
RUN pip install runpod websocket-client librosa

WORKDIR /

RUN git clone https://github.com/comfyanonymous/ComfyUI.git && \
    cd /ComfyUI && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/Comfy-Org/ComfyUI-Manager.git && \
    cd ComfyUI-Manager && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/city96/ComfyUI-GGUF && \
    cd ComfyUI-GGUF && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/kijai/ComfyUI-KJNodes && \
    cd ComfyUI-KJNodes && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite && \
    cd ComfyUI-VideoHelperSuite && \
    pip install -r requirements.txt
    
RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/orssorbit/ComfyUI-wanBlockswap

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/kijai/ComfyUI-MelBandRoFormer && \
    cd ComfyUI-MelBandRoFormer && \
    pip install -r requirements.txt

RUN cd /ComfyUI/custom_nodes && \
    git clone https://github.com/kijai/ComfyUI-WanVideoWrapper && \
    cd ComfyUI-WanVideoWrapper && \
    pip install -r requirements.txt


# RUN wget -q https://huggingface.co/Kijai/WanVideo_comfy_GGUF/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk_Single_Q8.gguf -O /ComfyUI/models/diffusion_models/Wan2_1-InfiniteTalk_Single_Q8.gguf
# RUN wget -q https://huggingface.co/Kijai/WanVideo_comfy_GGUF/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk_Multi_Q8.gguf -O /ComfyUI/models/diffusion_models/Wan2_1-InfiniteTalk_Multi_Q8.gguf
# RUN wget -q https://huggingface.co/city96/Wan2.1-I2V-14B-480P-gguf/resolve/main/wan2.1-i2v-14b-480p-Q8_0.gguf -O /ComfyUI/models/diffusion_models/wan2.1-i2v-14b-480p-Q8_0.gguf

# Descarga de modelos en PARALELO.
# Secuencialmente son ~45 GB en fila india y el build supera el limite de
# 30 minutos que impone RunPod. Lanzandolas a la vez, el tiempo total lo
# marca el archivo mas grande en lugar de la suma. Ademas queda una sola
# capa, lo que reduce tambien el tiempo de exportacion.
# Descarga de modelos: paralelo DENTRO de cada bloque, varias capas.
#
# Con las nueve en un unico RUN la descarga es rapida pero la capa
# resultante (~45 GB) tarda 26 min en exportarse y el build supera el
# limite de 30 min de RunPod. Con nueve RUN separados pasa lo contrario:
# export rapido pero descarga secuencial de 25 min.
#
# Repartiendo en varias capas se consiguen las dos cosas: cada base de
# 15.8 GB va en la suya y el resto agrupado, con paralelismo interno.




# Base de 720P: mismo Wan2.1 I2V 14B pero entrenado a esa resolucion.
# El adaptador de InfiniteTalk (nodo 120) es el mismo para ambas bases,
# asi que el handler puede elegir una u otra sin cambiar nada mas.



# Los modelos NO viven en la imagen.
#
# Metidos aqui hacian crecer la imagen hasta 45 GB: el build superaba el
# limite de 30 minutos de RunPod y cada worker frio tenia que bajarsela
# entera. Ahora viven en un Network Volume montado en /runpod-volume, que
# persiste entre workers y despliegues. sync_models.sh los descarga la
# primera vez y en los arranques siguientes solo comprueba que estan.
COPY . .
RUN chmod +x /entrypoint.sh /sync_models.sh

CMD ["/entrypoint.sh"]