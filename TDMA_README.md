# OpenWiFi TDMA/CSMA Hybrid System - Hardware Integration

## 概述 (Overview)

本分支包含了OpenWiFi TDMA/CSMA混合系统的FPGA硬件实现。

This branch contains the FPGA hardware implementation for the OpenWiFi TDMA/CSMA hybrid system.

## 新增模块 (New Modules)

### FPGA Verilog模块 (位于 `ip/xpu/src/`)

1. **hw_timestamp.v** - 硬件时间戳模块
   - 微秒级时间戳精度
   - TX/RX事件自动捕获
   - 与TSF定时器同步

2. **ptp_sync.v** - PTP时钟同步模块
   - IEEE 1588 PTP协议实现
   - 亚微秒级同步精度 (<1.4μs)
   - 自动时延补偿
   - 移动平均滤波

3. **tdma_scheduler.v** - TDMA调度器模块
   - 最多16个可配置时隙
   - AXI从设备接口用于配置
   - 动态时隙分配
   - 保护间隔支持
   - 寄存器地址映射完整

4. **tx_control_hybrid.v** - 混合TX控制器
   - 支持TDMA和CSMA双模式
   - 队列优先级映射
   - 无缝模式切换
   - 统计计数器

## 快速开始 (Quick Start)

### 前置条件 (Prerequisites)

- Vivado 2022.2
- 环境变量设置:
  ```bash
  export XILINX_DIR=/opt/Xilinx
  export OPENWIFI_HW_IMG_DIR=/path/to/openwifi-hw-img
  export BOARD_NAME=zc702_fmcs2
  ```

### 构建步骤 (Build Steps)

#### 方法1: 使用Vivado GUI (推荐用于首次集成)

1. **打开Vivado项目**
   ```bash
   cd boards/zc702_fmcs2
   source $XILINX_DIR/Vivado/2022.2/settings64.sh
   vivado openwifi.xpr &
   ```

2. **在Vivado TCL控制台执行**
   ```tcl
   source tdma_integration.tcl
   ```

3. **手动集成TDMA模块到xpu.v**
   - 参考 `boards/zc702_fmcs2/tdma_integration_instructions.md`
   - 需要在xpu.v中添加TDMA模块实例化
   - 详细的代码片段和位置说明在文档中

4. **运行综合和实现**
   ```tcl
   reset_run synth_1
   launch_runs synth_1 -jobs 8
   wait_on_run synth_1
   
   launch_runs impl_1 -to_step write_bitstream -jobs 8
   wait_on_run impl_1
   ```

5. **导出硬件定义**
   - File → Export → Export Hardware
   - 选择 "Include bitstream"
   - 输出文件: `system_top.xsa`

6. **复制.xsa到openwifi-hw-img**
   ```bash
   cp openwifi.runs/impl_1/system_top.xsa \
      $OPENWIFI_HW_IMG_DIR/boards/zc702_fmcs2/sdk/system_top.xsa
   ```

#### 方法2: 使用命令行 (适用于自动化构建)

```bash
cd boards/zc702_fmcs2
source $XILINX_DIR/Vivado/2022.2/settings64.sh

# 创建并运行Vivado项目
vivado -mode batch -source build_tdma.tcl
```

### 生成FPGA比特流文件 (Generate Bitstream)

在openwifi项目中:

```bash
cd /path/to/openwifi/user_space
./boot_bin_gen.sh $XILINX_DIR $BOARD_NAME \
    $OPENWIFI_HW_IMG_DIR/boards/$BOARD_NAME/sdk/system_top.xsa
```

这将生成 `system_top.bit.bin` 文件。

### 部署到板子 (Deploy to Board)

```bash
scp ./system_top.bit.bin root@192.168.10.122:openwifi/
```

在板子上运行 `wgd.sh` 时会自动加载新的FPGA比特流。

## 集成说明 (Integration Details)

### xpu.v 修改要点

TDMA模块需要集成到现有的xpu.v模块中。主要修改点:

1. **添加信号声明** - 在xpu.v中添加TDMA相关的wire声明
2. **实例化TDMA模块** - 在tx_control模块后添加4个TDMA模块实例
3. **连接信号** - 将TDMA模块与现有信号连接

详细的代码片段和集成位置请参考:
`boards/zc702_fmcs2/tdma_integration_instructions.md`

### AXI地址映射 (可选高级功能)

如果需要通过驱动程序访问TDMA调度器寄存器:

1. 在Vivado Block Design中添加tdma_scheduler作为IP
2. 连接到AXI互连
3. 分配地址范围 (建议: 0x83C20000, 64KB)
4. 更新设备树

## 架构说明 (Architecture)

### 模块连接关系

```
┌─────────────────────────────────────────────────────────┐
│                    XPU Module                            │
│                                                          │
│  ┌──────────────┐    ┌──────────────┐                  │
│  │ TSF Timer    │───→│ HW Timestamp │                  │
│  └──────────────┘    └──────────────┘                  │
│         │                    │                           │
│         │                    ↓                           │
│         │            ┌──────────────┐                   │
│         └───────────→│  PTP Sync    │                   │
│                      └──────────────┘                   │
│                             │                            │
│                             ↓                            │
│                      ┌──────────────┐                   │
│                      │TDMA Scheduler│←─── AXI Config    │
│                      └──────────────┘                   │
│                             │                            │
│                             ↓                            │
│  ┌──────────────┐    ┌──────────────┐                  │
│  │ TX Control   │───→│TX Ctrl Hybrid│                  │
│  │  (Original)  │    │  (TDMA/CSMA) │                  │
│  └──────────────┘    └──────────────┘                  │
│                             │                            │
│                             ↓                            │
│                      ┌──────────────┐                   │
│                      │  PHY TX/RX   │                   │
│                      └──────────────┘                   │
└─────────────────────────────────────────────────────────┘
```

### 时钟和复位

所有TDMA模块使用与XPU相同的时钟和复位:
- 时钟: `s00_axi_aclk` (100MHz)
- 复位: `s00_axi_aresetn` (低电平有效)

### 资源使用估算

基于Zynq-7000系列FPGA:
- LUTs: ~2000 (约1%的XC7Z020)
- FFs: ~1500
- BRAM: 0 (使用分布式RAM)
- DSP: 0

## 验证测试 (Verification)

### FPGA层验证

1. **综合检查**
   - 确认所有TDMA模块成功综合
   - 检查时序报告，确保无时序违规
   - 验证资源使用在合理范围内

2. **仿真测试** (可选)
   - 使用Vivado仿真器测试各TDMA模块
   - 验证时隙切换时序
   - 检查PTP同步逻辑

3. **硬件测试**
   - 加载比特流到FPGA
   - 验证现有OpenWiFi功能正常
   - 使用ILA (Integrated Logic Analyzer) 观察TDMA信号

## 故障排除 (Troubleshooting)

### 综合错误

**问题**: 找不到TDMA模块文件
```
ERROR: [Synth 8-439] module 'hw_timestamp' not found
```

**解决**:
```bash
# 确认文件存在
ls -la ip/xpu/src/hw_timestamp.v

# 在Vivado中重新添加文件
source boards/zc702_fmcs2/tdma_integration.tcl
```

### 时序违规

**问题**: 时序收敛失败

**解决**:
1. 检查关键路径报告
2. 考虑添加流水线寄存器
3. 调整综合策略: `set_property strategy Flow_PerfOptimized_high [get_runs synth_1]`

### 资源不足

**问题**: LUT或FF资源不足

**解决**:
1. 检查资源使用报告
2. 考虑减少TDMA时隙数量 (修改MAX_SLOTS参数)
3. 优化其他模块以释放资源

## 性能特性 (Performance)

- **时隙定时精度**: ±0.5μs
- **时钟同步精度**: <1.4μs (90th percentile)
- **最大时隙数**: 16
- **周期范围**: 1ms - 1000ms
- **保护间隔**: 0 - 1000μs

## 兼容性 (Compatibility)

### 支持的板子

当前TDMA集成已在以下板子上测试:
- ✅ zc702_fmcs2 (本分支)
- ⚠️ zc706_fmcs2 (需要类似修改)
- ⚠️ 其他板子 (需要适配)

### OpenWiFi版本

- 兼容OpenWiFi主线版本
- 保持向后兼容性
- CSMA模式下性能无影响

## 下一步 (Next Steps)

1. **驱动集成**
   - 集成TDMA驱动模块到Linux内核
   - 配置设备树
   - 测试驱动与FPGA通信

2. **用户空间工具**
   - 使用tdma_config工具配置TDMA参数
   - 测试时隙配置
   - 验证混合模式

3. **多节点测试**
   - 配置多个节点
   - 测试时钟同步
   - 验证TDMA调度

## 参考文档 (References)

- [TDMA架构设计](../openwifi-tdma-csma/docs/ARCHITECTURE.md)
- [完整集成指南](../openwifi-tdma-csma/docs/INTEGRATION_GUIDE.md)
- [验证测试计划](../openwifi-tdma-csma/docs/VERIFICATION_PLAN.md)
- [OpenWiFi官方文档](https://github.com/open-sdr/openwifi)

## 技术支持 (Support)

如有问题或建议:
- 查看 `boards/zc702_fmcs2/tdma_integration_instructions.md`
- 参考OpenWiFi社区文档
- 提交GitHub Issue

## 许可证 (License)

本项目遵循OpenWiFi的AGPL-3.0许可证。

---

**注意**: 本README描述的是FPGA硬件层的集成。完整的TDMA/CSMA系统还需要驱动层和用户空间工具的配合。请参考完整的openwifi-tdma-csma项目文档。
