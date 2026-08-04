# Imagen minima, solo para comprobar si el servicio de build de RunPod
# funciona en este repositorio. No sirve para nada mas.
FROM alpine:3.20
RUN echo "EL BUILD DE RUNPOD FUNCIONA EN ESTE REPOSITORIO"
CMD ["sh", "-c", "echo listo; sleep 3600"]
