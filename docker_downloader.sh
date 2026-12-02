#!/usr/bin/env bash
# Based on user's original script :contentReference[oaicite:0]{index=0}
set -euo pipefail

# 用法:
#   ./docker_downloader.sh <ubuntu_codename> <arch>
#   # 若不提供参数，将自动检测本机的 Ubuntu 代号与架构并下载
#
# 示例:
#   ./docker_downloader.sh noble amd64
#
# 会在当前目录下创建名为 <codename> 的文件夹，并下载最新版本：
#   containerd.io_<version>_<arch>.deb
#   docker-ce_<version>_<arch>.deb
#   docker-ce-cli_<version>_<arch>.deb
#   docker-buildx-plugin_<version>_<arch>.deb
#   docker-compose-plugin_<version>_<arch>.deb

# -------- 自动检测逻辑 --------
detect_codename() {
  local codename=""
  if [[ -r /etc/os-release ]]; then
    codename="$(. /etc/os-release; echo "${VERSION_CODENAME:-}")"
  fi
  if [[ -z "${codename}" ]] && command -v lsb_release >/dev/null 2>&1; then
    codename="$(lsb_release -cs 2>/dev/null || true)"
  fi
  # 兜底：尝试从 sources.list 中猜测
  if [[ -z "${codename}" ]] && [[ -r /etc/apt/sources.list ]]; then
    codename="$(grep -Eo 'ubuntu .* (jammy|kinetic|lunar|mantic|noble|oracular)' /etc/apt/sources.list \
      | grep -Eo '(jammy|kinetic|lunar|mantic|noble|oracular)' | head -n1 || true)"
  fi
  echo "${codename}"
}

detect_arch() {
  local arch=""
  if command -v dpkg >/dev/null 2>&1; then
    arch="$(dpkg --print-architecture 2>/dev/null || true)"
  fi
  if [[ -z "${arch}" ]]; then
    # uname -m 映射到 Debian/Ubuntu 的架构名
    case "$(uname -m)" in
      x86_64)   arch="amd64" ;;
      aarch64)  arch="arm64" ;;
      armv7l)   arch="armhf" ;;
      s390x)    arch="s390x" ;;
      *)        arch="" ;;
    esac
  fi
  echo "${arch}"
}

CODENAME="${1:-}"
ARCH="${2:-}"

if [[ -z "${CODENAME}" || -z "${ARCH}" ]]; then
  auto_code="$(detect_codename)"
  auto_arch="$(detect_arch)"
  if [[ -z "${CODENAME}" ]]; then CODENAME="${auto_code}"; fi
  if [[ -z "${ARCH}" ]]; then ARCH="${auto_arch}"; fi
  if [[ -z "${CODENAME}" || -z "${ARCH}" ]]; then
    echo "Usage: $0 <ubuntu_codename> <arch>"
    echo "Example: $0 noble amd64"
    echo "Auto-detect failed. Please provide parameters explicitly."
    exit 1
  fi
  echo ">> Auto-detected: codename=${CODENAME}, arch=${ARCH}"
fi

OUTDIR="${CODENAME}"
mkdir -p "${OUTDIR}"

BASE="https://download.docker.com/linux/ubuntu"
POOL_URL="${BASE}/dists/${CODENAME}/pool/stable/${ARCH}/"

PKGS=(
  containerd.io
  docker-ce
  docker-ce-cli
  docker-buildx-plugin
  docker-compose-plugin
)

# 查找指定包的最新文件名
latest_filename() {
  local pkg="$1"
  local html
  html="$(curl -fsSL "${POOL_URL}")" || return 1

  mapfile -t files < <(
    grep -Eo 'href="[^"]+\.deb"' <<<"$html" \
    | sed -E 's/^href="([^"]+)".*$/\1/' \
    | grep -E "^${pkg}_[^_]+_${ARCH}\.deb$" || true
  )

  ((${#files[@]})) || { echo ""; return 0; }

  printf '%s\n' "${files[@]}" \
  | awk -F'_' '{print $2 " " $0}' \
  | sort -V -k1,1 \
  | tail -n1 \
  | awk '{print $2}'
}

# 下载单个文件
download_one() {
  local fname="$1"
  if [[ -z "${fname}" ]]; then
    echo "  ! skip: no file found"
    return 1
  fi

  local url="${POOL_URL}${fname}"
  local out="${OUTDIR}/${fname}"

  if [[ -f "${out}" ]]; then
    echo "  - exists: ${fname}"
    return 0
  fi

  echo "  - downloading: ${fname}"
  curl -fL --retry 3 --retry-delay 2 -o "${out}" "${url}"
}

echo "==> Pool URL: ${POOL_URL}"
echo "==> Output directory: ${OUTDIR}"
echo "==> Detecting latest versions..."

declare -A files_map
for pkg in "${PKGS[@]}"; do
  fname="$(latest_filename "${pkg}")"
  if [[ -z "${fname}" ]]; then
    echo "  ! ${pkg}: not found"
  else
    echo "  + ${pkg}: ${fname}"
    files_map["${pkg}"]="${fname}"
  fi
done

echo
echo "==> Downloading packages in parallel..."
# 并行下载（最多 5 个并发）
export -f download_one
export POOL_URL OUTDIR
printf '%s\n' "${files_map[@]}" | xargs -I{} -P 5 bash -c 'download_one "{}"'

echo
echo "==> All files saved in: ${OUTDIR}"
ls -1 "${OUTDIR}" || true

echo
echo "Install offline with:"
echo "  sudo dpkg -i ${OUTDIR}/*.deb || sudo apt -f install -y"

