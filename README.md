# GCC Multi-Version Toolchain Builder (`x86_64` & `aarch64`)

Automated Docker and GitHub Actions builder for precompiled **GCC C/C++ toolchains** (such as `16.1.0` and `16.2.0`) targeting **Ubuntu 24.04 LTS (Noble)** and **Ubuntu 26.04 LTS**.

Each build compiles both a **native `x86_64` compiler** and a **cross-target `aarch64` (ARM64) compiler**, runs automated C++23 compilation and QEMU user-mode execution tests, and packages the output into:
1. A symlink-preserving **`.tar.zst`** archive
2. A standalone **`.deb`** Debian package for clean `apt`/`dpkg` installation

---

## Directory Layout

```text
.
├── .github/
│   └── workflows/
│       └── build-gcc.yml   # Parallel CI build, QEMU verification, .tar.zst + .deb packaging & release
├── Dockerfile              # Multi-stage Ubuntu 24.04 builder parameterized via ARG GCC_VERSION
├── build-deb.sh            # Debian (.deb) packaging wrapper for side-by-side GCC installations
└── README.md
```

### Installed Filesystem Layout

Each GCC version installs into its own isolated prefix under `/usr/local/gcc-<VERSION>` so multiple versions (e.g., `16.1.0` and `16.2.0`) can coexist without `libstdc++.so.6` or binary collisions:

```text
/usr/local/gcc-16.2.0/
├── x86_64-linux-gnu/
│   ├── bin/
│   │   ├── x86_64-linux-gnu-gcc-16.2.0
│   │   └── x86_64-linux-gnu-g++-16.2.0
│   └── lib64/
│       └── libstdc++.so.6
└── aarch64-linux-gnu/
    ├── bin/
    │   ├── aarch64-linux-gnu-gcc-16.2.0
    │   └── aarch64-linux-gnu-g++-16.2.0
    └── aarch64-linux-gnu/
        └── lib64/
            └── libstdc++.so.6
```

---

## Option 1: Install from GitHub Releases (Recommended)

### A. Install via `.deb` Package (Ubuntu 24.04 / 26.04 & WSL)

Download the `.deb` package from the [Releases](../../releases) page and install it with `apt` (which automatically installs all runtime libraries and cross-sysroot dependencies):

```bash
# Example for GCC 16.2.0 (can be installed side-by-side with 16.1.0)
gh release download gcc-16.2.0 --pattern "gcc-16.2.0-toolchain_16.2.0-1_amd64.deb*"
sha256sum -c gcc-16.2.0-toolchain_16.2.0-1_amd64.deb.sha256

sudo apt-get update
sudo apt-get install -y ./gcc-16.2.0-toolchain_16.2.0-1_amd64.deb
source /etc/profile.d/gcc-16.2.0.sh
```

To uninstall cleanly at any time:

```bash
sudo apt-get remove --purge -y gcc-16.2.0-toolchain
```

### B. Install via `.tar.zst` Archive (Manual / CI Runners)

```bash
# 1. Install runtime libraries and cross-sysroots
sudo apt-get update && sudo apt-get install -y --no-install-recommends \
    zstd libisl23 libmpc3 libmpfr6 libgmp10 libc6-dev \
    binutils binutils-aarch64-linux-gnu \
    libc6-dev-arm64-cross linux-libc-dev-arm64-cross

# Fix hardcoded /usr/aarch64-linux-gnu paths in Ubuntu's cross-libc linker scripts
sudo sed -i 's|/usr/aarch64-linux-gnu||g' \
    /usr/aarch64-linux-gnu/lib/libc.so \
    /usr/aarch64-linux-gnu/lib/libm.so

# 2. Download, verify, and extract into /usr/local
gh release download gcc-16.2.0 --pattern "gcc-16.2.0-ubuntu24.04-x86_64-aarch64.tar.zst*"
sha256sum -c gcc-16.2.0-ubuntu24.04-x86_64-aarch64.tar.zst.sha256
sudo tar --zstd -xf gcc-16.2.0-ubuntu24.04-x86_64-aarch64.tar.zst -C /usr/local

# 3. Register runtime libraries and PATH
echo "/usr/local/gcc-16.2.0/x86_64-linux-gnu/lib64" | sudo tee /etc/ld.so.conf.d/gcc-16.2.0-x86_64.conf
sudo ldconfig
echo 'export PATH="/usr/local/gcc-16.2.0/x86_64-linux-gnu/bin:/usr/local/gcc-16.2.0/aarch64-linux-gnu/bin:$PATH"' | sudo tee /etc/profile.d/gcc-16.2.0.sh
source /etc/profile.d/gcc-16.2.0.sh
```

---

## Option 2: Use in Downstream GitHub Actions Workflows

```yaml
- name: Install GCC 16.2.0 Toolchain (x86_64 & aarch64)
  env:
    GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}
  run: |
    gh release download gcc-16.2.0 \
      --repo AceOfSnakes/gcc-16.2.0-toolchain \
      --pattern "gcc-16.2.0-toolchain_16.2.0-1_amd64.deb*"
    sha256sum -c gcc-16.2.0-toolchain_16.2.0-1_amd64.deb.sha256
    sudo apt-get update
    sudo apt-get install -y ./gcc-16.2.0-toolchain_16.2.0-1_amd64.deb
    echo "/usr/local/gcc-16.2.0/x86_64-linux-gnu/bin:/usr/local/gcc-16.2.0/aarch64-linux-gnu/bin" >> "$GITHUB_PATH"
```

---

## Building New Versions

### Triggering via GitHub Actions (Tag Push)

Push a tag formatted as `gcc-<MAJOR>.<MINOR>.<PATCH>` to build both architectures in parallel, run QEMU verification, and publish a new GitHub Release:

```bash
git tag gcc-16.1.0 && git push origin gcc-16.1.0
git tag gcc-16.2.0 && git push origin gcc-16.2.0
```

You can also trigger a build manually from **Actions -> Build and Release GCC Toolchain -> Run workflow**.

### Building Locally with Docker

```bash
GCC_VERSION=16.2.0

# 1. Build the multi-stage image
DOCKER_BUILDKIT=1 docker build --build-arg GCC_VERSION=${GCC_VERSION} -t gcc-${GCC_VERSION}-builder:latest .

# 2. Export and create the .tar.zst archive
mkdir -p ./export
docker run --rm -v "$PWD/export:/export" gcc-${GCC_VERSION}-builder:latest
tar --zstd -cf "gcc-${GCC_VERSION}-ubuntu24.04-x86_64-aarch64.tar.zst" -C ./export "gcc-${GCC_VERSION}"
sha256sum "gcc-${GCC_VERSION}-ubuntu24.04-x86_64-aarch64.tar.zst" > "gcc-${GCC_VERSION}-ubuntu24.04-x86_64-aarch64.tar.zst.sha256"
sudo rm -rf ./export

# 3. Build the .deb package
./build-deb.sh "${GCC_VERSION}" "${GCC_VERSION}-1" "gcc-${GCC_VERSION}-ubuntu24.04-x86_64-aarch64.tar.zst"
```

---

## Usage Examples

### Native `x86_64` Compilation

```bash
x86_64-linux-gnu-g++-16.2.0 -O2 -std=c++23 main.cpp -o app_x86_64
./app_x86_64
```

### Cross `aarch64` Compilation

```bash
# Dynamically linked (requires target board to have matching libstdc++.so.6)
aarch64-linux-gnu-g++-16.2.0 -O2 -std=c++23 main.cpp -o app_aarch64

# Statically linked C++ runtime (recommended for portability across ARM64 Linux distros)
aarch64-linux-gnu-g++-16.2.0 -O2 -std=c++23 -static-libstdc++ -static-libgcc main.cpp -o app_aarch64_standalone
```

### Testing `aarch64` Binaries on `x86_64` via QEMU

```bash
sudo apt-get install -y qemu-user
qemu-aarch64 -L /usr/aarch64-linux-gnu \
  -E LD_LIBRARY_PATH=/usr/local/gcc-16.2.0/aarch64-linux-gnu/aarch64-linux-gnu/lib64 \
  ./app_aarch64
```
