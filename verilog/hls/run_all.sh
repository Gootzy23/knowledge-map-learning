#!/usr/bin/env bash

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build-server"
HLS_SETTINGS="/tools/Xilinx/Vitis_HLS/2024.2/settings64.sh"

if [ -f "$HLS_SETTINGS" ]; then
    source "$HLS_SETTINGS"
fi

cd "$PROJECT_DIR"

if [ ! -d "$BUILD_DIR" ]; then
    cmake -S . -B "$BUILD_DIR" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_CXX_FLAGS="-I${XILINX_HLS}/include"
fi

if cmake --build "$BUILD_DIR" -j"$(nproc)"; then
    passed=0
    failed=0

    for test in tb_add tb_maxpool tb_conv tb_deconv
    do
        echo
        echo "========================================"
        echo "运行 $test"
        echo "========================================"

        if "$BUILD_DIR/$test"; then
            echo "$test：通过"
            passed=$((passed + 1))
        else
            echo "$test：失败"
            failed=$((failed + 1))
        fi
    done

    echo
    echo "========================================"
    echo "测试汇总"
    echo "========================================"
    echo "通过：$passed"
    echo "失败：$failed"

    if [ "$failed" -eq 0 ]; then
        echo "全部测试通过"
    else
        echo "存在测试失败"
    fi
else
    echo "编译失败，请检查上方输出"
fi

echo "测试执行结束"
