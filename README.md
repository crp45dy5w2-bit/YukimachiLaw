<p align="center">
  <img src="docs/icon.png" width="128" alt="Yukimachi Law のアイコン">
</p>

<h1 align="center">Yukimachi Law</h1>

<p align="center">法令と判例を、しずかに引く。<br>雪の町の、小さな六法（macOS）</p>

---

## できること

- **いまの法令を読む**：e-Gov 法令検索の条文を、明朝体の読みやすい形で。よく引く28の法令は棚から、ほかは名前や略称でさがせます
- **条から判例へ**：条の番号を押すと、参照法条にその条がある最高裁の判例が、待たずに並びます。「裁判所のサイト」に切りかえると、高裁や地裁、新しい判例、判決の本文までさがせます
- **判例から条へ**：判示事項・裁判要旨・参照法条を表示し、参照法条を押すとその条文へ飛びます。判決の全文もアプリの中で読めます
- **条文のことばでさがす**：「つきまとい」のように、ことばの出てくる法令をさがして、その場所を開きます
- **番号で飛ぶ**：`709` や `724の2` と打つとその条へ
- **しおり**：条文にも判例にも
- **昼と夜**：⌘D で切りかえ。一度開いた条文は、ネットがなくても読めます

## 気をつけること

- 裁判所のサイトに載っているのは、判決のうちの一部です。「見つからない＝判例がない」ではありません
- 手もとの索引は令和6年5月7日までの65,468件です（判決の本文は入っていません）。それより新しい判例は「裁判所のサイト」でさがしてください
- 民訴法のように全面的に作りかえられた法律では、昔の判例の条の番号は別のものです。「旧民訴法」として分けています
- 裁判所の検索は2000件をこえると結果を出しません。そのときは、ことばを足してしぼってください
- 改正で番号が変わった条では、別の中身の判例が混ざることがあります
- 法律相談のかわりにはなりません

## データについて

- 条文：[e-Gov 法令検索](https://laws.e-gov.go.jp/)（法令API Version 2）
- 判例の索引：[japanese-law-analysis/data_set](https://github.com/japanese-law-analysis/data_set)（CC0）から作りました
- 判例の検索と全文：[裁判所ウェブサイト 裁判例検索](https://www.courts.go.jp/hanrei/search1/index.html)。押したときに、そのつど1回だけ聞きに行きます。このアプリは裁判所や e-Gov とは関係のない、個人の作ったものです

## 自分でビルドする

Xcode で `YukimachiLaw.xcodeproj` を開いて ⌘R。

| 場所 | 中身 |
| --- | --- |
| `Law.swift` | 条文の形、e-Gov API、XML の読みとり、棚の法令 |
| `Courts.swift` | 裁判例検索、結果と詳細の読みとり、参照法条 |
| `CaseIndex.swift` / `cases.sqlite` | 手もとの判例の索引（作りなおすときは `Tools/build_index.sh`） |
| `LawStore.swift` | 開いている条文・判例・しおり |
| `LawPane.swift` / `CasePane.swift` / `YukimachiLawApp.swift` | 画面 |

姉妹アプリ：[Yukimachi](https://github.com/crp45dy5w2-bit/Yukimachi)（書く）、[Yukimachi Bunko](https://github.com/crp45dy5w2-bit/YukimachiBunko)（読む）、[Yukimachi Timer](https://github.com/crp45dy5w2-bit/YukimachiTimer)（はかる）、[Yukimachi Monitor](https://github.com/crp45dy5w2-bit/YukimachiMonitor)（見る）、[Yukimachi Chord](https://github.com/crp45dy5w2-bit/YukimachiChord)（弾く）、[Yukimachi Tantei](https://github.com/crp45dy5w2-bit/YukimachiTantei)（さがす）、[Yukimachi Kissa](https://github.com/crp45dy5w2-bit/YukimachiKissa)（話す）、[Yukimachi Kamenoko](https://github.com/crp45dy5w2-bit/YukimachiKamenoko)（眺める）、[Yukimachi Yozora](https://github.com/crp45dy5w2-bit/YukimachiYozora)（見上げる）、[Yukimachi micro.](https://github.com/crp45dy5w2-bit/YukimachiMicro)（のぞく）、[Yukimachi cosmos.](https://github.com/crp45dy5w2-bit/YukimachiCosmos)（見届ける）、[Yukimachi atom.](https://github.com/crp45dy5w2-bit/YukimachiAtom)（くっつける）、[Yukimachi quanta.](https://github.com/crp45dy5w2-bit/YukimachiQuanta)（そそぐ）、[Yukimachi Drive](https://github.com/crp45dy5w2-bit/YukimachiDrive)（歪ませる）

## ライセンス

[MIT License](LICENSE)

---

<p align="center"><sub>POWERED BY CLAUDE CODE</sub></p>
