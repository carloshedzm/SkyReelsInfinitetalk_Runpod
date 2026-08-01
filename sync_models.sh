#!/bin/bash
#
# Sincroniza los modelos en el Network Volume y apunta ComfyUI hacia el.
#
# Los modelos no viven dentro de la imagen: eso la hacia crecer hasta 45 GB,
# el build superaba el limite de 30 minutos de RunPod y cada worker frio
# tenia que descargarsela entera. Aqui viven en /runpod-volume, que persiste
# entre workers y despliegues.
#
# Es idempotente: solo descarga lo que falta. El primer worker paga la
# descarga una vez; los siguientes arrancan en segundos.
#
set -e

VOL="${RUNPOD_VOLUME_PATH:-/runpod-volume}"
DEST="$VOL/ComfyUI/models"

if [ ! -d "$VOL" ]; then
    echo "AVISO: no hay Network Volume montado en $VOL."
    echo "       Se usaran los modelos locales de la imagen, si los hay."
    exit 0
fi

mkdir -p "$DEST/diffusion_models" "$DEST/vae" "$DEST/text_encoders" \
         "$DEST/clip_vision" "$DEST/loras"

# baja <url> <ruta_destino>  — omite el archivo si ya existe con tamano > 0
baja() {
    if [ -s "$2" ]; then
        echo "  ya esta: $(basename "$2")"
    else
        echo "  bajando: $(basename "$2")"
        wget -q --tries=3 --timeout=60 "$1" -O "$2.parcial"
        mv "$2.parcial" "$2"   # renombrado atomico: nunca queda a medias
    fi
}

HF="https://huggingface.co"
D="$DEST/diffusion_models"

echo "=== Sincronizando modelos en $DEST ==="

# ── InfiniteTalk (multitalk) ──────────────────────────────────────
baja "$HF/Kijai/WanVideo_comfy_fp8_scaled/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk-Single_fp8_e4m3fn_scaled_KJ.safetensors" "$D/Wan2_1-InfiniteTalk-Single_fp8_e4m3fn_scaled_KJ.safetensors" &
baja "$HF/Kijai/WanVideo_comfy_fp8_scaled/resolve/main/InfiniteTalk/Wan2_1-InfiniteTalk-Multi_fp8_e4m3fn_scaled_KJ.safetensors" "$D/Wan2_1-InfiniteTalk-Multi_fp8_e4m3fn_scaled_KJ.safetensors" &

# ── Bases de Wan 2.1 I2V: 480p y 720p ─────────────────────────────
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Wan2_1-I2V-14B-480P_fp8_e4m3fn.safetensors" "$D/Wan2_1-I2V-14B-480P_fp8_e4m3fn.safetensors" &
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Wan2_1-I2V-14B-720P_fp8_e4m3fn.safetensors" "$D/Wan2_1-I2V-14B-720P_fp8_e4m3fn.safetensors" &
wait

# ── SkyReels V3 ───────────────────────────────────────────────────
baja "$HF/Kijai/WanVideo_comfy_fp8_scaled/resolve/main/SkyReelsV3/Wan21-SkyReelsV3-A2V_fp8_scaled_mixed.safetensors" "$D/Wan21-SkyReelsV3-A2V_fp8_scaled_mixed.safetensors" &

# ── Wan 2.2 S2V ───────────────────────────────────────────────────
baja "$HF/Kijai/WanVideo_comfy_fp8_scaled/resolve/main/S2V/Wan2_2-S2V-14B_fp8_e4m3fn_scaled_KJ.safetensors" "$D/Wan2_2-S2V-14B_fp8_e4m3fn_scaled_KJ.safetensors" &
wait

# ── LongCat Avatar ────────────────────────────────────────────────
baja "$HF/Kijai/WanVideo_comfy/resolve/main/LongCat/LongCat-Avatar-15_bf16.safetensors" "$D/LongCat-Avatar-15_bf16.safetensors" &
baja "$HF/Kijai/WanVideo_comfy/resolve/main/LongCat/LongCat-Avatar-15_dmd_distill_lora_rank128_bf16.safetensors" "$DEST/loras/LongCat-Avatar-15_dmd_distill_lora_rank128_bf16.safetensors" &
wait

# ── Ovi (video + audio a la vez) ──────────────────────────────────
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Ovi/Wan_2_2_Ovi_audio_model_bf16.safetensors" "$D/Wan_2_2_Ovi_audio_model_bf16.safetensors" &
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Ovi/Wan_2_2_Ovi_video_model_bf16.safetensors" "$D/Wan_2_2_Ovi_video_model_bf16.safetensors" &
wait

baja "$HF/Kijai/WanVideo_comfy/resolve/main/Ovi/mmaudio_vae_16k_bf16.safetensors" "$D/mmaudio_vae_16k_bf16.safetensors" &
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Ovi/mmaudio_vocoder_bigvgan_best_netG_bf16.safetensors" "$D/mmaudio_vocoder_bigvgan_best_netG_bf16.safetensors" &

# ── Piezas compartidas: VAE, codificadores, lora ──────────────────
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Wan2_1_VAE_bf16.safetensors" "$DEST/vae/Wan2_1_VAE_bf16.safetensors" &
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Wan2_2_VAE_bf16.safetensors" "$DEST/vae/Wan2_2_VAE_bf16.safetensors" &
baja "$HF/Kijai/WanVideo_comfy/resolve/main/umt5-xxl-enc-fp8_e4m3fn.safetensors" "$DEST/text_encoders/umt5-xxl-enc-fp8_e4m3fn.safetensors" &
baja "$HF/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/clip_vision/clip_vision_h.safetensors" "$DEST/clip_vision/clip_vision_h.safetensors" &
baja "$HF/Kijai/MelBandRoFormer_comfy/resolve/main/MelBandRoformer_fp16.safetensors" "$D/MelBandRoformer_fp16.safetensors" &
baja "$HF/Kijai/WanVideo_comfy/resolve/main/Lightx2v/lightx2v_I2V_14B_480p_cfg_step_distill_rank64_bf16.safetensors" "$DEST/loras/lightx2v_I2V_14B_480p_cfg_step_distill_rank64_bf16.safetensors" &
wait

# ComfyUI busca en /ComfyUI/models; lo reemplazamos por un enlace al volumen.
if [ ! -L /ComfyUI/models ]; then
    rm -rf /ComfyUI/models
    ln -s "$DEST" /ComfyUI/models
    echo "=== /ComfyUI/models -> $DEST ==="
fi

echo "=== Modelos listos ($(du -sh "$DEST" 2>/dev/null | cut -f1)) ==="
