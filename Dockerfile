# syntax=docker/dockerfile:1
FROM ubuntu:24.04 AS base

ARG GCC_VERSION=16.2.0
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential bison flex libgmp-dev libmpfr-dev libmpc-dev libisl-dev \
    texinfo wget ca-certificates xz-utils file \
    g++-aarch64-linux-gnu binutils-aarch64-linux-gnu \
    libc6-dev-arm64-cross linux-libc-dev-arm64-cross \
    && sed -i 's|/usr/aarch64-linux-gnu||g' \
       /usr/aarch64-linux-gnu/lib/libc.so \
       /usr/aarch64-linux-gnu/lib/libm.so \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
RUN wget -q "https://ftp.gnu.org/gnu/gcc/gcc-${GCC_VERSION}/gcc-${GCC_VERSION}.tar.xz" \
    && tar -xf "gcc-${GCC_VERSION}.tar.xz" \
    && rm "gcc-${GCC_VERSION}.tar.xz"

# ---------------------------------------------------------
# Stage 1: Native x86_64 -> /usr/local/gcc-${GCC_VERSION}/x86_64-linux-gnu
# ---------------------------------------------------------
FROM base AS build-x86_64
ARG GCC_VERSION=16.2.0
WORKDIR /src/build-x86_64
RUN "../gcc-${GCC_VERSION}/configure" -v \
    --build=x86_64-linux-gnu --host=x86_64-linux-gnu --target=x86_64-linux-gnu \
    --prefix="/usr/local/gcc-${GCC_VERSION}/x86_64-linux-gnu" \
    --program-prefix=x86_64-linux-gnu- --program-suffix="-${GCC_VERSION}" \
    --with-as=/usr/bin/x86_64-linux-gnu-as --with-ld=/usr/bin/x86_64-linux-gnu-ld \
    --enable-checking=release --enable-languages=c,c++ \
    --disable-multilib --disable-bootstrap \
    && make -s -j"$(nproc)" MAKEINFO=true \
    && make -s install-strip DESTDIR=/out MAKEINFO=true \
    && rm -rf /src/build-x86_64 "/src/gcc-${GCC_VERSION}"

# ---------------------------------------------------------
# Stage 2: Cross aarch64 -> /usr/local/gcc-${GCC_VERSION}/aarch64-linux-gnu
# ---------------------------------------------------------
FROM base AS build-aarch64
ARG GCC_VERSION=16.2.0
WORKDIR /src/build-aarch64
RUN "../gcc-${GCC_VERSION}/configure" -v \
    --build=x86_64-linux-gnu --host=x86_64-linux-gnu --target=aarch64-linux-gnu \
    --prefix="/usr/local/gcc-${GCC_VERSION}/aarch64-linux-gnu" \
    --with-sysroot=/usr/aarch64-linux-gnu --with-native-system-header-dir=/include \
    --program-prefix=aarch64-linux-gnu- --program-suffix="-${GCC_VERSION}" \
    --with-as=/usr/bin/aarch64-linux-gnu-as --with-ld=/usr/bin/aarch64-linux-gnu-ld \
    --enable-checking=release --enable-languages=c,c++ \
    --disable-multilib \
    && make -s -j"$(nproc)" MAKEINFO=true \
    && make -s install-strip DESTDIR=/out MAKEINFO=true \
    && rm -rf /src/build-aarch64 "/src/gcc-${GCC_VERSION}"

# ---------------------------------------------------------
# Final Stage: Side-by-side layout under /usr/local/gcc-${GCC_VERSION}
# ---------------------------------------------------------
FROM ubuntu:24.04 AS final
ARG GCC_VERSION=16.2.0
ENV DEBIAN_FRONTEND=noninteractive
ENV GCC_VERSION=${GCC_VERSION}

RUN apt-get update && apt-get install -y --no-install-recommends \
    libisl23 libmpc3 libmpfr6 libgmp10 libc6-dev \
    binutils binutils-aarch64-linux-gnu \
    libc6-dev-arm64-cross linux-libc-dev-arm64-cross \
    && sed -i 's|/usr/aarch64-linux-gnu||g' \
       /usr/aarch64-linux-gnu/lib/libc.so \
       /usr/aarch64-linux-gnu/lib/libm.so \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build-x86_64 "/out/usr/local/gcc-${GCC_VERSION}" "/usr/local/gcc-${GCC_VERSION}"
COPY --from=build-aarch64 "/out/usr/local/gcc-${GCC_VERSION}" "/usr/local/gcc-${GCC_VERSION}"

RUN echo "/usr/local/gcc-${GCC_VERSION}/x86_64-linux-gnu/lib64" > "/etc/ld.so.conf.d/gcc-${GCC_VERSION}-x86_64.conf" \
    && ldconfig

ENV PATH="/usr/local/gcc-${GCC_VERSION}/x86_64-linux-gnu/bin:/usr/local/gcc-${GCC_VERSION}/aarch64-linux-gnu/bin:${PATH}"
CMD ["sh", "-c", "cp -a /usr/local/gcc-${GCC_VERSION} /export/"]
