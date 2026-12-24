# moonlaz：用 MoonBit 读写 LAZ 点云

[English](README.md)

LAZ 是激光雷达点云常用的无损压缩格式，美国地质调查局的激光雷达数据就是用它发布的。moonlaz 用 MoonBit 实现了 LAZ 的压缩和解压，不绑定 C++ 库，在 native、wasm、wasm-gc、js 四个后端上得到的结果逐字节相同。

[`wrMamba/moonlas`](https://mooncakes.io/docs/wrMamba/moonlas) 能分析和编辑 LAS 文件，但读不了 LAZ。两个库接起来，就能直接处理 LAZ 文件。

## 在浏览器里看点云

打开 <https://andreib180.github.io/moonlaz/>，把 .las 或 .laz 文件拖进去就能看。文件由编译成 JavaScript 的本库在浏览器里解压，不会上传。网页打开时先显示一小块真实地形。源码在 [viewer](viewer)，是一个单独的模块。

图里是美国大提顿国家公园的一块地形，文件里有 171 万个点，画出了其中 100 万个。数据来自美国地质调查局。

![河两岸的树林，按高度着色，旁边是点数、点格式、范围和分类](viewer/screenshot.png)

## 功能

- 点格式 0 到 10 的压缩和解压，每种格式现有的两个版本都支持。
- 整个文件在 LAS 和 LAZ 之间互转。LAS 转成 LAZ 再转回来，和原文件逐字节相同。
- 借助块表直接跳到任意一个点，不用从头解压。
- 点格式 6 到 10 可以只解需要的字段，省下解其他字段的时间。
- 数据有问题时返回错误，不会让程序崩溃。这种格式没有校验码，所以有些损坏发现不了。

不做的：多线程；修改文件头和点（用 moonlas）；空间索引。整个文件要读进内存，单个文件不超过 2 GB。

## 安装

    moon add AndreiB180/laz

在 `moon.pkg` 里引入：

    import {
      "AndreiB180/laz",
      "AndreiB180/laz/las",
    }

## 最短的用法

`bytes` 是整个文件的内容，LAS 和 LAZ 都可以：

    let file = @las.LasFile::parse(bytes)
    println("\{file.count} points of format \{file.format}")
    let points = file.points() // 点的原始记录，压缩过的会先解压
    let laz = file.to_laz()    // 压缩成 LAZ，反过来用 to_las

跳读、只解部分字段、分批写入的写法见 [README.md](README.md)。那里的代码是测试的一部分，每次提交都会运行。

## 跑一遍例子

    git clone https://github.com/AndreiB180/moonlaz
    cd moonlaz
    moon update
    moon run examples/info
    moon run examples/convert examples/data/grand-teton.laz points.las
    moon run examples/ground

第一个打印文件的点数、范围和分类。第二个把 LAZ 解压成 LAS。第三个借助 moonlas 挑出地面点，再压缩成 LAZ。

## 怎么确认结果是对的

对照的是 laz-rs 0.14.0 和 LASzip，下面这些每次提交都会在 GitHub 上重跑：

- 13200 组随机点。压缩后的字节和解出来的点，在四个后端上都和 laz-rs 相同。
- 三个真实文件，最大的有 171 万个点。解出来的点和 laz-rs、LASzip 相同，重新压缩后和 laz-rs 逐字节相同。
- 13200 组被截断或改坏的数据。没有一组崩溃或卡死，也没有出现两边都解压成功、点却不一样的情况。
- 本库写的文件，LASzip、laz-rs 和 laspy 都能正确读出来。

只装 MoonBit 就能跑的部分：

    moon test --release
    moon run --release cmd/conformance

完整的对照步骤、速度，以及和两个原版不一样的地方，见 [README.md](README.md)。移植时的笔记在 [docs/porting-notes.zh.md](docs/porting-notes.zh.md)。

## 许可证

Apache-2.0。格式和算法出自 Martin Isenburg 的 LASzip，Rust 版 laz-rs 的作者是 Thomas Montaigu。见 `LICENSE` 和 `NOTICE`。
