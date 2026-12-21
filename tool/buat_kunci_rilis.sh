#!/usr/bin/env bash
# Membuat kunci tanda tangan release dan android/key.properties.
# Jalankan sendiri di terminal: bash tool/buat_kunci_rilis.sh
# Path bisa diganti lewat TALLY_KEYSTORE dan TALLY_KEY_PROPERTIES.
set -euo pipefail
set +x
umask 077
export LC_ALL=C

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
keystore=${TALLY_KEYSTORE:-$HOME/keys/tally-release.jks}
props=${TALLY_KEY_PROPERTIES:-$repo/android/key.properties}
# Gradle membaca storeFile relatif terhadap android/app, jadi simpan path absolut.
[[ $keystore == /* ]] || keystore=$PWD/$keystore

gagal() {
  printf 'Gagal: %s\n' "$*" >&2
  exit 1
}

# keytool dan Gradle tidak membaca path non-ASCII dengan benar.
[[ $keystore != *[![:print:]]* ]] || gagal "path keystore harus ASCII; atur TALLY_KEYSTORE."

if command -v keytool >/dev/null 2>&1; then
  keytool=$(command -v keytool)
elif [[ -x $HOME/.local/share/android-studio/jbr/bin/keytool ]]; then
  keytool=$HOME/.local/share/android-studio/jbr/bin/keytool
else
  gagal "keytool tidak ditemukan. Pasang JDK (mis. sudo apt install default-jdk) atau Android Studio, lalu jalankan lagi."
fi

for berkas in "$keystore" "$props"; do
  if [[ -e $berkas || -L $berkas ]]; then
    gagal "$berkas sudah ada dan tidak akan ditimpa. Pindahkan dulu bila memang ingin membuat kunci baru."
  fi
done

printf 'Password kunci (minimal 8 karakter, tidak tampil saat diketik): ' >&2
IFS= read -rs sandi || gagal "password tidak terbaca."
printf '\nUlangi password: ' >&2
IFS= read -rs ulang || gagal "password tidak terbaca."
printf '\n' >&2
[[ $sandi == "$ulang" ]] || gagal "kedua password tidak sama."
((${#sandi} >= 8)) || gagal "password minimal 8 karakter."
[[ $sandi == *[!\ ]* ]] || gagal "password tidak boleh hanya spasi."
# Huruf beraksen atau emoji dibaca berbeda oleh keytool dan Gradle.
[[ $sandi != *[![:print:]]* ]] || gagal "pakai huruf, angka, spasi, dan tanda baca biasa saja (ASCII)."
unset ulang

# Escape untuk format .properties Java.
escape() {
  local v=${1//\\/\\\\}
  local depan=""
  while [[ $v == " "* ]]; do
    depan+='\ '
    v=${v# }
  done
  printf '%s%s' "$depan" "$v"
}

selesai=0
buat_keystore=0
buat_props=0
sementara=""
bersihkan() {
  if [[ -n $sementara ]]; then rm -rf -- "$sementara"; fi
  if ((!selesai)); then
    if ((buat_keystore)); then rm -f -- "$keystore"; fi
    if ((buat_props)); then rm -f -- "$props"; fi
  fi
}
trap bersihkan EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

folder=$(dirname -- "$keystore")
if [[ ! -d $folder ]]; then
  mkdir -p -- "$folder"
  chmod 700 -- "$folder"
elif [[ -z ${TALLY_KEYSTORE:-} ]]; then
  chmod 700 -- "$folder"
fi

# Dibuat di folder sementara milik proses ini, lalu dipasang dengan ln yang gagal bila
# tujuan sudah ada. Jadi berkas buatan proses lain tidak pernah ditimpa atau dihapus.
sementara=$(mktemp -d -- "$folder/.buat-kunci.XXXXXX")
baru=$sementara/baru.jks
# -storepass:env: password lewat environment, tidak terlihat di daftar proses.
# Keystore PKCS12 memakai password yang sama untuk kuncinya.
if ! keluaran=$(TALLY_SANDI=$sandi "$keytool" -genkeypair -keystore "$baru" \
  -storetype PKCS12 -storepass:env TALLY_SANDI -alias tally -keyalg RSA -keysize 2048 \
  -validity 10000 -dname "CN=Tally" 2>&1); then
  printf '%s\n' "$keluaran" >&2
  gagal "keytool tidak bisa membuat keystore."
fi
chmod 600 -- "$baru"

daftar=$(TALLY_SANDI=$sandi "$keytool" -J-Duser.language=en -list -v -keystore "$baru" \
  -storepass:env TALLY_SANDI -alias tally 2>&1) || gagal "keystore tidak bisa dibaca kembali."
sidik=$(printf '%s\n' "$daftar" | grep -E '^[[:space:]]*SHA(1|256):') ||
  gagal "sidik jari tidak ditemukan."

ln -T -- "$baru" "$keystore" || gagal "$keystore tidak bisa dibuat (sudah ada?)."
buat_keystore=1

(set -C && : >"$props") || gagal "$props tidak bisa dibuat (sudah ada?)."
buat_props=1
{
  printf 'storeFile=%s\n' "$(escape "$keystore")"
  printf 'storePassword=%s\n' "$(escape "$sandi")"
  printf 'keyAlias=tally\n'
  printf 'keyPassword=%s\n' "$(escape "$sandi")"
} >"$props"
chmod 600 -- "$props" 2>/dev/null || true
unset sandi
selesai=1

printf '%s\n' "$sidik"
printf '\nCadangkan %s DAN passwordnya di tempat aman.\n' "$keystore"
printf 'Tanpa keduanya, update tidak bisa dipasang di atas app yang sudah ada.\n'
