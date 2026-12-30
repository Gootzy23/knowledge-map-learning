# AI 加速器算子映射与硬件实现学习仓库（knowledge-map-learning）

## 一、项目概览

本仓库用于记录人工智能硬件加速器相关的学习与实验代码，内容按抽象层级由高到低分为三部分：使用 NumPy 建模的分块矩阵乘与卷积数据流映射（`convolution/`）、采用 PyTorch 与 NumPy 编写的 LPU 指令级功能仿真及算子参考实现（`lpu/`），以及面向 U-Net 量化算子与片上总线写合并的 HLS 参考模型和 SystemVerilog RTL 设计（`verilog/`）。

## 二、分块矩阵乘与卷积映射（`convolution/`）

该目录通过四个递进脚本，以 NumPy 模拟硬件加速器中常见的数据排布变换与多级存储切分过程，基础计算块尺寸定义为 `M0 = 3`、`N0 = 4`、`K0 = C0 = 5`。

| 文件 | 主要内容 |
|---|---|
| [`convolution/lib.py`](convolution/lib.py) | 提供对齐辅助函数、参考卷积实现以及张量数据排布转换工具。 |
| [`convolution/step1.py`](convolution/step1.py) | 实现四维分块矩阵乘法（`M1K1M0K0 × N1K1N0K0` 得到 `M1N1M0N0`），并与直接矩阵乘结果比对。 |
| [`convolution/step2.py`](convolution/step2.py) | 引入 DDR 至 L1、L0 的多级分块搬运流程，支持偏置累加、部分和累加与反量化操作。 |
| [`convolution/step3.py`](convolution/step3.py) | 实现支持步长、填充与空洞率的 `im2col` 变换（`CHW` 转换为 `MK`），并验证卷积等价性。 |
| [`convolution/step4.py`](convolution/step4.py) | 结合 `BHWC` 到 `C1BHWC0` 再到 `M1K1M0K0` 的分块搬运与 `im2col`，完成分块卷积计算与结果校验。 |

在安装 Python 与 NumPy 的环境下，可在 `convolution/` 目录中依次运行各步骤脚本进行校验：

```bash
cd convolution
python step1.py
python step2.py
python step3.py
python step4.py
```

## 三、LPU 指令级功能仿真与参考算子（`lpu/`）

`lpu/` 目录围绕矩阵-向量协同架构（默认分块参数 `M0 = N0 = C0 = 8`、`K0_Byte = 16`）建立了指令级功能模型与算子验证用例，涵盖片外与片上数据搬运、矩阵乘单元以及归约与激活等向量语义。

| 路径 | 主要内容 |
|---|---|
| [`lpu/common.py`](lpu/common.py) / [`lpu/utils.py`](lpu/utils.py) | 定义分块常量、随机测试用例生成函数及张量比对工具。 |
| [`lpu/isa.py`](lpu/isa.py) | 封装 `ISA` 类，模拟 GDMA（GM 与 UB、LMB、RMB、PMB 之间搬运）、LDMA（片上搬运与转置）及 MXU（`int8` 与 `fp16` 矩阵乘）。 |
| [`lpu/semantic.py`](lpu/semantic.py) | 实现 `Broadcast`、`Binary`、`Unary`、`Reduce` 与 `Attention` 等向量级语义原语。 |
| [`lpu/ops/matmul.py`](lpu/ops/matmul.py) | 调用 `ISA` 接口实现单级分块、两级分块及右矩阵转置三种矩阵乘算子。 |
| [`lpu/ops/activation.py`](lpu/ops/activation.py) | 利用 `ISA` 与向量语义实现 `softmax`、`layernorm`、`rmsnorm`、`sigmoid` 和 `silu`。 |
| [`lpu/ref/`](lpu/ref/) | 包含多头注意力与分块注意力（`attention.py`）、多维归约（`reduce.py`）及带旋转位置编码的 `RoPEAttention` 与 Transformer 模块（`transformer.py`）；`ffn.py` 当前为空占位文件。 |
| [`lpu/test.py`](lpu/test.py) | 使用 `unittest` 组织 `BlockTestMatmul` 与 `BlockTestActivation` 测试集，将算子输出与 PyTorch 参考结果逐项比对。 |

在安装 PyTorch 与 NumPy 后，可执行以下单元测试：

```bash
cd lpu
python test.py
```

## 四、量化算子 HLS 与 SystemVerilog RTL 实现（`verilog/`）

`verilog/` 目录分为高层综合参考（`verilog/hls/`）和寄存器传输级实现（`verilog/rtl/`）两个子目录。

### 4.1 Vitis HLS 参考模型（`verilog/hls/`）

该目录是一个 C++14 CMake 工程（工程名 `unet`），使用 Vitis HLS 头文件实现面向 U-Net 的流式定点算子。头文件位于 [`verilog/hls/include/`](verilog/hls/include/)，包括通用流工具与位宽参数定义（`stream_tools.h`、`unet_v1_params.h`、`utils.h`）以及逐元素加法（`add.h`）、二维卷积（`conv.h`）、反卷积（`deconv.h`）和最大池化（`maxpool.h`）算子；对应的四个 C++ 测试程序位于 [`verilog/hls/test/`](verilog/hls/test/)（`tb_add.cpp`、`tb_conv.cpp`、`tb_deconv.cpp`、`tb_maxpool.cpp`）。构建前需确保本机已配置 Vitis HLS 头文件路径（[`verilog/hls/CMakeLists.txt`](verilog/hls/CMakeLists.txt) 中默认指向 `/tools/Xilinx/2025.1/Vitis/include`）：

```bash
cd verilog/hls
cmake -B build && cmake --build build
```

### 4.2 SystemVerilog RTL 设计与仿真（`verilog/rtl/`）

RTL 设计包含 U-Net 量化算子的流式握手实现、基础存储与延迟元件以及一个写请求合并模块，各设计文件通过 [`verilog/rtl/filelist.f`](verilog/rtl/filelist.f) 统一索引，说明见下表。

| 模块文件 | 功能说明 |
|---|---|
| [`verilog/rtl/design/add.sv`](verilog/rtl/design/add.sv) | 双输入 valid/ready 握手逐元素有符号加法单元。 |
| [`verilog/rtl/design/conv.sv`](verilog/rtl/design/conv.sv) / [`conv_mac.sv`](verilog/rtl/design/conv_mac.sv) | 参数化流式卷积模块及乘加计算单元，支持输入与输出通道折叠。 |
| [`verilog/rtl/design/deconv.sv`](verilog/rtl/design/deconv.sv) / [`deconv_mac.sv`](verilog/rtl/design/deconv_mac.sv) | 参数化反卷积（转置卷积）模块及配套乘加单元，内部采用行缓冲组织窗口数据。 |
| [`verilog/rtl/design/maxpool_2x2.sv`](verilog/rtl/design/maxpool_2x2.sv) | 2×2 流式最大池化模块，带输出反压保持逻辑。 |
| [`verilog/rtl/design/wrgen_req_merge.sv`](verilog/rtl/design/wrgen_req_merge.sv) | 连续地址写请求合并模块，默认输入数据位宽 512 位、掩码 64 位、地址步长 64，可将连续请求合并输出。 |
| [`verilog/rtl/design/delayline.sv`](verilog/rtl/design/delayline.sv) / [`ram.sv`](verilog/rtl/design/ram.sv) / [`rom.sv`](verilog/rtl/design/rom.sv) | 延迟线、片上随机存储器与只读存储器基础模块。 |

[`verilog/rtl/data/`](verilog/rtl/data/) 目录存放激励生成脚本（`gen_add.py`、`gen_conv.py`、`gen_deconv.py`、`gen_maxpool.py`、`gen_merge_data.py`）、参数配置头文件（`.svh`）及导出的 `.mem`/`.bin` 测试向量。[`verilog/rtl/test/`](verilog/rtl/test/) 下包含 `add`、`conv`、`deconv`、`maxpool_2x2` 与 `merge` 五个单元测试目录，配套 Synopsys VCS 编译仿真和 Verdi 波形查看脚本（自动加载 [`verilog/rtl/set_env.sh`](verilog/rtl/set_env.sh) 设置 `PROJECT_PATH`）。在具备 VCS 与 Verdi 环境的 Linux 主机上，进入对应测试目录执行即可：

```bash
cd verilog/rtl/test/conv   # 也可切换为 add、deconv、maxpool_2x2 或 merge
make sim
```

## 五、仓库目录结构

```text
.
├── convolution/                  # NumPy 分块矩阵乘与 im2col 分块卷积建模脚本
├── lpu/                          # LPU ISA 功能仿真、算子实现、参考模型与单元测试
│   ├── ops/                      # 矩阵乘与激活/归一化算子实现
│   └── ref/                      # Attention、Reduce、Transformer 参考代码（ffn.py 待补充）
└── verilog/
    ├── hls/                      # U-Net 量化算子 Vitis HLS C++ 参考与测试程序
    └── rtl/
        ├── design/               # 10 个 SystemVerilog RTL 模块
        ├── data/                 # 测试向量生成脚本、配置文件与激励/参考数据
        └── test/                 # 5 个模块的 VCS/Verdi 单元测试与 Makefile
```
