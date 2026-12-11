# Termux-Python-Toys

个人工具与脚本仓库，当前仅展示 `SVG/` 目录下的纹章矢量复刻成果。

## Ender Lilies / Ender Magnolia 纹章 SVG

《终焉之莉莉》（Ender Lilies）与《Ender Magnolia》中部分纹章与图形的矢量（SVG）复刻，配套页面位于仓库的 `SVG/` 目录下。

### 目录结构与源文件

- `SVG/EnderLilies/`
  - `白纹章.html`
  - `不死纹章.html`
  - `边陲之国纹章.html`
  - `交互式-终焉之莉莉Ender Lilies.html`
- `SVG/EnderMagnolia/`
  - `Ender Magnolia标题纹章.html`

### 可导出的 SVG

#### Ender Lilies

| 文件名                        | 说明          |
| :---------------------------- | :------------ |
| `white-crest.svg`             | 白纹章        |
| `undying-crest.svg`           | 不死纹章      |
| `white-crest-embroidered.svg` | 白纹章·饰纹版 |

#### Ender Magnolia

| 文件名                                  | 说明                       |
| :-------------------------------------- | :------------------------- |
| `ender-magnolia-crest-lineart.svg`      | 彩窗菱形纹章，纯线稿       |
| `ender-magnolia-crest-glow.svg`         | 彩窗菱形纹章，模拟发光效果 |
| `ender-magnolia-crest-with-wings-*.svg` | 同上，带两翼的标题背景）   |

### 导出方式

各图形由 `SVG/` 目录下对应的 HTML 页面生成，直接用浏览器打开对应页面即可查看与导出 SVG。

### 使用说明

- **样式控制**：部分图形的颜色支持通过 CSS 变量或 `currentColor` 调整，嵌入网页时可直接覆盖。
- **滤镜兼容**：发光效果使用了 SVG 滤镜（`feGaussianBlur`、`feMerge`）。部分旧版软件可能无法完整渲染。
- **还原度**：整体上仅为同人向复刻，未实现与原作像素级一致的还原。

## 许可与声明

图形中的纹章与标识元素归属原作版权方所有，本仓库内容仅用于个人同人创作与学习交流，请勿用于商业用途。