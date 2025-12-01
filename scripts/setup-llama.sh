#!/bin/bash
#
# Setup script for llama.cpp static library
# Run this once before building the Xcode project
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
LLAMA_DIR="$PROJECT_DIR/llama.cpp"

echo "==> Setting up llama.cpp for Rulfo"

# Clone llama.cpp if not present
if [ ! -d "$LLAMA_DIR" ]; then
    echo "==> Cloning llama.cpp..."
    git clone https://github.com/ggerganov/llama.cpp.git "$LLAMA_DIR"
else
    echo "==> llama.cpp directory exists, pulling latest..."
    cd "$LLAMA_DIR"
    git pull
fi

# Build llama.cpp as static library with Metal
echo "==> Building llama.cpp static library with Metal support..."
cd "$LLAMA_DIR"
mkdir -p build
cd build

cmake \
    -DLLAMA_METAL=ON \
    -DBUILD_SHARED_LIBS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_SERVER=OFF \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    ..

cmake --build . --config Release -j$(sysctl -n hw.ncpu)

echo ""
echo "==> Build complete!"
echo ""
echo "Static library: $LLAMA_DIR/build/src/libllama.a"
echo ""
echo "Next steps:"
echo "  1. Download a GGUF model (e.g., qwen25-7b-instruct.Q4_K_M.gguf)"
echo "  2. Place it in Rulfo/Resources/ or ~/Library/Application Support/Rulfo/"
echo "  3. Open Rulfo.xcodeproj and build"
