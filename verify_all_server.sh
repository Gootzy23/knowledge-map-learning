#!/usr/bin/env bash

ROOT="${1:-$HOME/NPU}"
LOG_DIR="$ROOT/verify_logs"
PYTHON="${PYTHON:-python3}"
PASS=0
FAIL=0

mkdir -p "$LOG_DIR"

ok() {
    echo "[通过] $1"
    PASS=$((PASS + 1))
}

bad() {
    echo "[失败] $1（日志：$2）"
    FAIL=$((FAIL + 1))
}

echo "========================================"
echo "1. 卷积任务"
echo "========================================"

if "$PYTHON" -c "import numpy, torch" >/dev/null 2>&1; then
    for step in step1 step2 step3 step4; do
        log="$LOG_DIR/convolution_${step}.log"
        if (cd "$ROOT/convolution" && "$PYTHON" "$step.py") >"$log" 2>&1 \
           && ! grep -Eiq "traceback|(^|[^a-z])fail([^a-z]|$)" "$log"; then
            ok "convolution/$step.py"
        else
            bad "convolution/$step.py" "$log"
        fi
    done
else
    for step in step1 step2 step3 step4; do
        bad "convolution/$step.py" "$LOG_DIR/convolution_${step}.log"
    done
    echo "Python 缺少 numpy 或 torch：$PYTHON"
fi

echo
echo "========================================"
echo "2. HLS 用例"
echo "========================================"

HLS_DIR="$ROOT/verilog/hls"
HLS_BUILD="$HLS_DIR/build_verify"
mkdir -p "$HLS_BUILD"

for test in add maxpool conv deconv; do
    log="$LOG_DIR/hls_${test}.log"
    exe="$HLS_BUILD/tb_${test}"
    if (cd "$HLS_DIR" \
        && g++ -std=c++17 -Icompat -Iinclude "test/tb_${test}.cpp" -o "$exe" \
        && "$exe") >"$log" 2>&1 \
       && grep -q "Test Passed" "$log"; then
        ok "HLS/$test"
    else
        bad "HLS/$test" "$log"
    fi
done

echo
echo "========================================"
echo "3. RTL 用例"
echo "========================================"

RTL_DIR="$ROOT/verilog/rtl"
if [ -f "$RTL_DIR/set_env.sh" ]; then
    source "$RTL_DIR/set_env.sh" >/dev/null 2>&1
fi

for test in add maxpool_2x2 conv deconv merge; do
    log="$LOG_DIR/rtl_${test}.log"
    if (cd "$RTL_DIR/test/$test" && make sim) >"$log" 2>&1; then
        if [ "$test" = "merge" ]; then
            if grep -q "Test Done" "$log" && ! grep -Eq "Error at|Error:" "$log"; then
                ok "RTL/$test"
            else
                bad "RTL/$test" "$log"
            fi
        elif grep -q "TEST PASSED" "$log"; then
            ok "RTL/$test"
        else
            bad "RTL/$test" "$log"
        fi
    else
        bad "RTL/$test" "$log"
    fi
done

echo
echo "========================================"
echo "4. LPU 用例"
echo "========================================"

LPU_TESTS=(
    test.BlockTestMatmul.test_matmul_tile_twice
    test.BlockTestMatmul.test_matmul_tile_once
    test.BlockTestMatmul.test_matmul_transpose
    test.BlockTestActivation.test_softmax
)

for test in "${LPU_TESTS[@]}"; do
    name="${test##*.}"
    log="$LOG_DIR/lpu_${name}.log"
    if (cd "$ROOT/lpu" && "$PYTHON" -m unittest "$test") >"$log" 2>&1 \
       && grep -q "OK" "$log"; then
        ok "LPU/$name"
    else
        bad "LPU/$name" "$log"
    fi
done

echo
echo "========================================"
echo "测试汇总"
echo "========================================"
echo "通过：$PASS"
echo "失败：$FAIL"
echo "日志目录：$LOG_DIR"

if [ "$FAIL" -eq 0 ]; then
    echo "全部 17 个用例通过"
    exit 0
fi

echo "有用例未通过，请查看对应日志"
exit 1
