#!/usr/bin/env bash
#
# Sube los MP4 de ~/Lives/Upload a Piero y genera sus portadas / preview.
#
#   ./upload-lives.sh 20260904            # sube 20260904*.mp4 y genera portadas
#   ./upload-lives.sh 202609             # sube 202609*.mp4 (todo el mes)
#   ./upload-lives.sh 20260904 --force   # regenera portadas aunque ya existan
#
# La carpeta destino en Piero se deduce del nombre del archivo (YYYYMMDD_...),
# p. ej. 20260904_... -> /archive/drive/2026/09 - SEPTIEMBRE/
#
# Variables opcionales de entorno:
#   LIVES_UPLOAD_DIR   carpeta de origen   (por defecto /Users/gabriel/Lives/Upload)
#   PIERO_SSH_ALIAS    alias SSH del NAS   (por defecto "piero")
#
set -euo pipefail

SRC="${LIVES_UPLOAD_DIR:-/Users/gabriel/Lives/Upload}"
REMOTE="${PIERO_SSH_ALIAS:-piero}"
GEN="/home/piero/tools/generate-vod-posters.py"
MESES=(ENERO FEBRERO MARZO ABRIL MAYO JUNIO JULIO AGOSTO SEPTIEMBRE OCTUBRE NOVIEMBRE DICIEMBRE)

PREFIX="${1:-}"
GEN_MODE="${2:---missing-only}"

if [[ -z "$PREFIX" ]]; then
  echo "Uso: $0 <prefijo-fecha> [--missing-only|--force]" >&2
  echo "Ej:  $0 20260904   |   $0 202609   |   $0 20260904 --force" >&2
  exit 2
fi
case "$GEN_MODE" in
  --missing-only|--force) ;;
  *) echo "El segundo argumento debe ser --missing-only o --force" >&2; exit 2 ;;
esac

shopt -s nullglob
files=("$SRC/$PREFIX"*.mp4)
if (( ${#files[@]} == 0 )); then
  echo "No hay archivos que coincidan con $SRC/$PREFIX*.mp4" >&2
  exit 1
fi

# Carpeta destino a partir del primer archivo: YYYYMMDD_...
first="$(basename "${files[0]}")"
year="${first:0:4}"
mon="${first:4:2}"
if [[ ! "$year" =~ ^20[0-9]{2}$ || ! "$mon" =~ ^(0[1-9]|1[0-2])$ ]]; then
  echo "El nombre '$first' no empieza por YYYYMMDD; no puedo deducir la carpeta destino." >&2
  exit 1
fi
dest_rel="${year}/${mon} - ${MESES[10#$mon - 1]}"
dest="/archive/drive/${dest_rel}"

echo ">> ${#files[@]} archivo(s) para subir:"
printf '   %s\n' "${files[@]##*/}"
echo ">> Destino: ${REMOTE}:${dest}/"

ssh "$REMOTE" "mkdir -p $(printf '%q' "$dest")"

# 1) Transferencia (rsync reanudable; .rsync-partial lo ignora el generador)
rsync -avhs \
  --info=progress2 \
  --stats \
  --partial \
  --partial-dir=".rsync-partial" \
  "${files[@]}" \
  "${REMOTE}:${dest}/"

# 2) Portadas: una llamada por archivo, ya en Piero, tras completar el rsync.
echo ">> Generando portadas (${GEN_MODE})"
ok=0
fail=0
for f in "${files[@]}"; do
  b="$(basename "$f")"
  remote_cmd="$(printf 'nice -n 15 ionice -c3 python3 %q %q %q --min-age-seconds 0' \
    "$GEN" "${dest}/${b}" "$GEN_MODE")"
  if ssh "$REMOTE" "$remote_cmd"; then
    ok=$((ok + 1))
  else
    fail=$((fail + 1))
    echo "   ERROR generando la portada de: $b" >&2
  fi
done

echo ">> Portadas: ${ok} ok, ${fail} con error"
echo ">> Verifica: https://drive.kala-vods.com/posters/${dest_rel// /%20}/"
(( fail == 0 ))
