# Công cụ Windows cho server không có sudo: MinGW để link DLL, Wine để chạy thử CarSML.exe, NSIS để dựng bộ cài.
FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd
ENV LANG=C.UTF-8 WINEDEBUG=-all WINEPREFIX=/opt/wineprefix
# hadolint ignore=DL3008
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      gcc libc6-dev gcc-mingw-w64-x86-64 wine wine64 \
 && rm -rf /var/lib/apt/lists/*
# Tạo sẵn Wine prefix để mỗi lần chạy thử không phải dựng lại.
RUN wineboot --init && /usr/lib/x86_64-linux-gnu/wine/wineserver --wait
# NSIS ở lớp riêng, sau cùng: thêm nó không phải tải lại MinGW và Wine.
# hadolint ignore=DL3008
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends nsis \
 && rm -rf /var/lib/apt/lists/*
