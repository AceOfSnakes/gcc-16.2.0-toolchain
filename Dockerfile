# syntax=docker/dockerfile:1
FROM ubuntu:24.04 AS base

ENV DEBIAN_FRONTEND=noninteractive

# Install host build dependencies and cross-binutils + target sysroot/libc
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    bison \
    flex \
    libgmp-dev \
    libmpfr-dev \
    libmpc-dev \
    libisl-dev \
    texinfo \
    wget \
    ca-certificates \
    xz-utils \
    file \
    g++-aarch64-linux-gnu \
    binutils-aarch64-linux-gnu \
    libc6-dev-arm64-cross \
    linux-libc-dev-arm64-cross \
    && rm -rf /var/lib/apt/lists/* \
    && sed -i 's|/usr/aarch64-linux-gnu||g' /usr/aarch64-linux-gnu/lib/libc.so /usr/aarch64-linux-gnu/lib/libm.so

WORKDIR /src

# Download and extract GCC 16.2.0
RUN wget -q https://ftp.gnu.org/gnu/gcc/gcc-16.2.0/gcc-16.2.0.tar.xz \
    && tar -xf gcc-16.2.0.tar.xz \
    && rm gcc-16.2.0.tar.xz

# ---------------------------------------------------------
# Stage 1: Native x86_64 -> /usr/local/x86_64-linux-gnu
# ---------------------------------------------------------
FROM base AS build-x86_64
WORKDIR /src/build-x86_64
RUN ../gcc-16.2.0/configure -v \
    --build=x86_64-linux-gnu \
    --host=x86_64-linux-gnu \
    --target=x86_64-linux-gnu \
    --prefix=/usr/local/x86_64-linux-gnu \
    --with-as=/usr/bin/x86_64-linux-gnu-as \
    --with-ld=/usr/bin/x86_64-linux-gnu-ld \
    --program-prefix=x86_64-linux-gnu- \
    --program-suffix=-16.2.0 \
    --enable-checking=release \
    --enable-languages=c,c++ \
    --disable-multilib \
    --disable-bootstrap \
    && make -j"$(nproc)" MAKEINFO=true \
    && make install-strip DESTDIR=/out MAKEINFO=true \
    && rm -rf /src/build-x86_64 /src/gcc-16.2.0

# ---------------------------------------------------------
# Stage 2: Cross aarch64 -> /usr/local/aarch64-linux-gnu
# ---------------------------------------------------------
FROM base AS build-aarch64
WORKDIR /src/build-aarch64
RUN ../gcc-16.2.0/configure -v \
    --build=x86_64-linux-gnu \
    --host=x86_64-linux-gnu \
    --target=aarch64-linux-gnu \
    --prefix=/usr/local/aarch64-linux-gnu \
    --with-sysroot=/usr/aarch64-linux-gnu \
    --with-native-system-header-dir=/include \
    --with-as=/usr/bin/aarch64-linux-gnu-as \
    --with-ld=/usr/bin/aarch64-linux-gnu-ld \
    --program-prefix=aarch64-linux-gnu- \
    --program-suffix=-16.2.0 \
    --enable-checking=release \
    --enable-languages=c,c++ \
    --disable-multilib \
    && make -j"$(nproc)" MAKEINFO=true \
    && make install-strip DESTDIR=/out MAKEINFO=true \
    && rm -rf /src/build-aarch64 /src/gcc-16.2.0

# ---------------------------------------------------------
# Final Stage: Merge both separated toolchains + runtime libs
# ---------------------------------------------------------
FROM ubuntu:24.04 AS final

ENV DEBIAN_FRONTEND=noninteractive

# Install runtime dependencies needed by GCC compiler binaries and cross-linking
RUN apt-get update && apt-get install -y --no-install-recommends \
    libisl23 \
    libmpc3 \
    libmpfr6 \
    libgmp10 \
    libc6-dev \
    binutils \
    binutils-aarch64-linux-gnu \
    libc6-dev-arm64-cross \
    linux-libc-dev-arm64-cross \
    && rm -rf /var/lib/apt/lists/* \
    && sed -i 's|/usr/aarch64-linux-gnu||g' /usr/aarch64-linux-gnu/lib/libc.so /usr/aarch64-linux-gnu/lib/libm.so

COPY --from=build-x86_64 /out/usr/local/x86_64-linux-gnu /usr/local/x86_64-linux-gnu
COPY --from=build-aarch64 /out/usr/local/aarch64-linux-gnu /usr/local/aarch64-linux-gnu

# Register x86_64 GCC 16.2.0 runtime libraries and add both bin folders to PATH
RUN echo "/usr/local/x86_64-linux-gnu/lib64" > /etc/ld.so.conf.d/gcc-16.2.0-x86_64.conf && ldconfig
ENV PATH="/usr/local/x86_64-linux-gnu/bin:/usr/local/aarch64-linux-gnu/bin:${PATH}"

# Default command exports /usr/local to a mounted volume at /export
CMD ["cp", "-a", "/usr/local/x86_64-linux-gnu", "/usr/local/aarch64-linux-gnu", "/export/"]
