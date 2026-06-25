# CodeIsland 桌面宠物开发进度

## 项目概述

为 CodeIsland 添加桌面宠物功能，基于 Claude (Clawd) 官方像素吉祥物在屏幕上显示并可拖动。

## 当前状态 (2026-06-23) ✅ v2.0 已完成

### v2.0 像素数据重新设计 - `ClawdSpriteData.swift`
- ✅ 基于官方 Clawd bot 设计重新设计
- ✅ 16x12 像素格式（比原来的 32x24 小）
- ✅ 简化调色板（4色：透明/黑色/桃色/白色）
- ✅ 留白设计（角色不占满边框）
- ✅ 三视图数据：正面 (front)、左侧 (left)、背面 (back)
- ✅ 行走动画：4帧循环 (walk1-4)
- ✅ 睡觉动画：1帧带呼吸效果 (sleep)
- ✅ 挥手动画：4帧循环 (wave1-4)
- ✅ 跳跃动画：3帧 (jump1-3)

### 像素数据系统 - `ClawdSpriteData.swift`
- ✅ 完整的调色板系统（7种颜色）
- ✅ 32x24 像素格式
- ✅ 三视图数据：正面 (front)、左侧 (left)、背面 (back)
- ✅ 行走动画：4帧循环 (walk1-4)
- ✅ 睡觉动画：1帧带呼吸效果 (sleep)
- ✅ 挥手动画：4帧循环 (wave1-4)
- ✅ 跳跃动画：3帧 (jump1-3)
- ✅ 数据验证系统

### 动画渲染系统 - `ClawdPetView.swift`
- ✅ 像素渲染引擎（Canvas）
- ✅ 动画状态管理（idle/walking/sleeping/waving/jumping）
- ✅ 方向感知（左/右翻转）
- ✅ 宽高比正确（32:24 = 4:3）
- ✅ 呼吸动画效果
- ✅ 跳跃动画带弹跳效果

### 宠物窗口控制 - `PetWindowController.swift`
- ✅ 窗口创建和显示
- ✅ 窗口级别：overlayWindow + 1（浮动在最前）
- ✅ 透明背景设置
- ✅ 拖拽交互（带阈值检测）
- ✅ 点击切换面板功能
- ✅ 自动移动动画（已启用）

### 动画控制器 - `PetAnimationController.swift`
- ✅ 移动状态机
- ✅ 方向变化通知
- ✅ 随机目标点选择
- ✅ 边界约束
- ✅ 拖拽状态处理

### 设置管理 - `Settings.swift`
- ✅ `petEnabled`: true（默认启用）
- ✅ `petSize`: 50（16x12 像素 + 留白）
- ✅ `petMovementSpeed`: 30.0（像素/秒）
- ✅ `petShowOnEdge`: "auto"
- ✅ 设置变更观察

## v2.0 像素数据规范

### 调色板（简化为 4 色）
| 代码 | 名称 | 颜色值 | 用途 |
|------|------|--------|------|
| 0 | transparent | 透明 | 背景/留白 |
| 1 | black | #000000 | 轮廓、眼睛、负空间 |
| 2 | peach | #E8A090 | 主体（桃色/珊瑚色） |
| 3 | white | #FFFFFF | 高光和细节 |

### 动画序列
- **行走**: walk1 → walk2 → walk3 → walk4 → 循环 (0.15s/帧)
- **挥手**: wave1 → wave2 → wave3 → wave4 → 循环 (0.2s/帧)
- **跳跃**: jump1 → jump2 → jump3 → jump1 (0.15s/帧)

## 技术要点

### 像素渲染方法
```swift
private func drawPixelSprite(context: GraphicsContext, size: CGSize, pixels: [Int], flipped: Bool = false)
```
- 支持 32x24 像素网格
- 自动居中对齐
- 水平翻转支持
- 像素重叠防止间隙

### 动画状态机
```
idle → walking (direction change)
idle → waving (gesture)
idle → jumping (interaction)
any → idle (timeout)
```

### 窗口配置
- 窗口大小：`petSize` x `petSize * 0.75`（50 x 37.5 默认）
- 窗口级别：`overlayWindow + 1`
- 背景：透明
- 阴影：启用
- 行为：全空间、静止、忽略循环
- 像素尺寸：16x12（带透明边距）

## 文件清单

| 文件 | 状态 | 说明 |
|------|------|------|
| `ClawdSpriteData.swift` | ✅ 完成 | 像素数据和调色板 |
| `ClawdPetView.swift` | ✅ 完成 | 像素渲染视图 |
| `PetView.swift` | ✅ 完成 | 容器视图和状态管理 |
| `PetWindowController.swift` | ✅ 完成 | 窗口控制器 |
| `PetAnimationController.swift` | ✅ 完成 | 动画控制器 |
| `Settings.swift` | ✅ 修改 | 宠物设置项 |
| `AppDelegate.swift` | ✅ 修改 | 宠物启动 |

## 下一步计划

### 短期优化
1. 添加更多动画状态（如工作状态的打字动画）
2. 实现边缘爬行功能
3. 添加交互反馈（如鼠标悬停反应）

### 长期功能
1. 添加更多吉祥物支持
2. 自定义动画系统
3. AI 工具状态联动（根据 AI 状态改变宠物行为）

## 已知问题

无重大问题。所有功能正常工作。

## 版本历史

### v2.0.0 (2026-06-23)
- ✅ 基于官方 Clawd bot 设计重新设计像素数据
- ✅ 尺寸缩小为 16x12（原 32x24 的约 1/2）
- ✅ 简化调色板为 4 色
- ✅ 添加留白设计，角色不占满边框
- ✅ 默认宠物大小改为 50px（原 200px 的 1/4）

### v1.0.0 (2026-06-23)
- ✅ 完成基础像素数据系统（32x24）
- ✅ 实现三视图（正面、侧面、背面）
- ✅ 完成行走、睡觉、挥手、跳跃动画
- ✅ 启用自动移动功能
