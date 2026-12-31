# CoreS3で最初に試す手順

M5Stack CoreS3で、noroshiが動くことと速さを確かめる手順です。**実物では確かめていません。** QEMU（パソコンの中の模擬のESP32-S3）では、出力先などの設定を変えたものが動きました。

## 要るもの

- CoreS3と、データを送れるUSB-Cケーブル。
- [development.md](development.md)の「Full setup」の環境。
- ESP-IDF v5.5.4と、[R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32)。gemを入れるので、配布されている完成品のファームウェアは使えません。

## 1. ファームウェアを組み立てる

R2P2-ESP32を、パッチを確かめた版にそろえて、noroshiのgemを足します。

```sh
export NOROSHI_DIR=/path/to/noroshi
git clone https://github.com/picoruby/R2P2-ESP32 && cd R2P2-ESP32
git checkout bdb575a && git submodule update --init
(cd components/picoruby-esp32/picoruby &&
 git fetch origin bfe79ff14051f0820415361abd3821a69392cfed && git checkout FETCH_HEAD && git submodule update --init --recursive)
git apply $NOROSHI_DIR/emulator/esp32s3/r2p2.patch
```

次に、CoreS3向けの設定で組み立てます。この`rake`の形はR2P2-ESP32の説明のとおりです。QEMUでは`idf.py`を使ったので、`rake`では試していません。

```sh
export NOROSHI_NATIVE=1        # 0なら計算部は普通のRuby
export PICORUBY_ROOT=$PWD/components/picoruby-esp32/picoruby
export SPINEL=~/src/spinel/bin/spinel SPINEL_MRBGEM_DIR=~/src/spinel-mrbgem
export SDKCONFIG_DEFAULTS="sdkconfig.defaults;sdkconfigs/usb_console;sdkconfigs/spiram_quad"
export PICORB_TASK_STACK_SIZE=32768
rake native:setup_esp32s3
rake native:picoruby:build
```

守ることが2つあります。どちらもQEMUで確かめています。

- **`spiram_quad`を必ず入れる。** CoreS3のPSRAM（外付けのメモリ）を使う設定です。内蔵メモリだけだと、Rubyが使える空きは約23KBで、fskで「hello」を読むだけでもメモリが足りなくなります。
- **`PICORB_TASK_STACK_SIZE=32768`を付ける。** 既定の8KBのままだと、起動時に`.rb`をコンパイルするだけであふれて、止まることがあります。noroshiを入れない素のR2P2でも起きます。

## 2. 確かめるプログラムを入れる

```sh
cp $NOROSHI_DIR/emulator/esp32s3/check.rb storage/home/app.rb
```

起動すると自動で動きます。もう一度組み立てると、ファイルが中に入ります。

## 3. 大きさを見る

アプリの枠は2,097,152バイトです。組み立ての最後に、残りが表示されます。QEMU向けの設定では、Spinel版で残り9%でした。Wi-Fiや別のgemを足すと、枠を広げる必要が出そうです。CoreS3のフラッシュは16MBなので、`partitions.csv`の`factory`の`2M`を増やし、`sdkconfig.defaults`の`FLASHSIZE`を合わせれば広げられるはずです（試していません）。

## 4. 書き込んで、出力を見る

```sh
rake flash
rake monitor | tee board.log
```

- [ ] `DONE`まで出て、再起動を繰り返さない。
- [ ] `OUT`と`TEXT`の行が、パソコンと同じ。

```sh
grep "^OUT\|^TEXT" board.log | tr -d '\r' > board.txt
$NOROSHI_DIR/build/host/host/bin/picoruby $NOROSHI_DIR/emulator/esp32s3/check.rb | grep "^OUT\|^TEXT" | diff - board.txt && echo 同じ
```

## 5. 速さを読む

`TIME`の行がマイクロ秒です。Ruby版とSpinel版の両方で記録します。

| 行 | 意味 | 目標 | QEMUで数えた命令の数（Ruby版、Spinel版） |
| --- | --- | --- | --- |
| `fsk.demodulate_1s` | 1秒の音の受信 | 500,000以下 | 6,940万、381万 |
| `fsk.modulate_1s` | 1秒の音を作る | 1,000,000以下 | 3,160万、195万 |
| `convolutional.decode` | 誤り訂正、枠1つぶん | なし | 7,640万、262万 |
| `qr.encode` | QRコード（版2）を1つ作る | なし | 1億1,350万、236万 |

命令の数は速さではありません。240MHzで0.5秒以内に1秒の音を読むには、Ruby版なら1命令あたり平均1.7クロックで済む必要があり、間に合わない見込みです。Spinel版なら1命令に31クロックまでかけられるので、余裕がある見込みです。どちらも計算だけの見込みで、確かめるのがこの手順の目的です。

`check.rb`の`MEM`の行で、Rubyのメモリの残りも記録します。

## 6. ケーブルで音を片方向に通す

5で間に合うと分かってからです。`protocols/itodenwa.rb`の決まりごと（100bps）で、パソコンが作った`protocols/hello.wav`をCoreS3に聞かせます。マイクから読むクラスがPicoRubyにないので、先にそれを作る必要があります。

うまくいかないときに疑う順番は、音の大きさ、サンプリング周波数、片方の音だけが弱いこと、です。
