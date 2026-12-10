#!/usr/bin/env bash
# Builds Node.js from source and writes node_<version>_linux_x64_<stack>_<sha8>.tgz to --output-dir.
# Runs as root inside the cloudfoundry/<stack> image, mirroring binary-builder's node recipe.
set -euo pipefail

version="" stack="" source_url="" source_sha256="" gcc_version="" ppa="" output_dir=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) version="$2" ;;
    --stack) stack="$2" ;;
    --source-url) source_url="$2" ;;
    --source-sha256) source_sha256="$2" ;;
    --gcc-version) gcc_version="$2" ;;
    --ppa) ppa="$2" ;;
    --output-dir) output_dir="$2" ;;
    *) echo "unknown argument $1" >&2; exit 1 ;;
  esac
  shift 2
done

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y python3 python3-pip software-properties-common
if [[ -n "${ppa}" ]]; then
  add-apt-repository -y "${ppa}"
  apt-get update
fi
apt-get install -y "gcc-${gcc_version}" "g++-${gcc_version}"
update-alternatives --install /usr/bin/gcc gcc "/usr/bin/gcc-${gcc_version}" 60 \
  --slave /usr/bin/g++ g++ "/usr/bin/g++-${gcc_version}"

work="$(mktemp -d)"
mkdir -p "${output_dir}"
curl -fsSL "${source_url}" -o "${work}/node.tar.gz"
echo "${source_sha256}  ${work}/node.tar.gz" | sha256sum -c -
tar xzf "${work}/node.tar.gz" -C "${work}"

dest="/tmp/node-v${version}-linux-x64"
(
  cd "${work}/node-v${version}"
  ./configure --prefix=/ --openssl-use-def-ca-store
  make -j"$(nproc)"
  make install DESTDIR="${dest}" PORTABLE=1
  cp LICENSE "${dest}/"
)

# Packing "." yields ./-prefixed paths, as the buildpack expects.
tar czf "${work}/node.tgz" -C "${dest}" .
sha256="$(sha256sum "${work}/node.tgz" | cut -d' ' -f1)"
artifact="node_${version}_linux_x64_${stack}_${sha256:0:8}.tgz"
mv "${work}/node.tgz" "${output_dir}/${artifact}"

# Smoke test: the artifact must report the requested version.
mkdir "${work}/test"
tar xzf "${output_dir}/${artifact}" -C "${work}/test"
[[ "$("${work}/test/bin/node" --version)" == "v${version}" ]]
echo "built ${artifact}"
