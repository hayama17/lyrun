# lyrun

起動の手順を飛ばすとコンパイルが通らない、小さなコンテナランタイム。
順番は [Lyren](https://github.com/lyren-lang/lyren) の型で守り、システムコールは C で呼ぶ。

```
lyrun ROOTFS COMMAND [ARG...]
```

| 場所 | 役割 |
| --- | --- |
| `proof/launch.lyr` | 手順のモデルと証明。実行中のコンテナは、pivot と confine をちょうど 1 回ずつ通っている |
| `proof/linux/` | Linux のオブジェクト、権限、syscall のモデル。説明は [docs/linux-model.md](docs/linux-model.md) にある。作りかけで、いずれ `proof/uts/` を置き換える |
| `proof/linux/runtime/` | create、子、start のプログラムと、その証明。設計は [docs/runtime-design.md](docs/runtime-design.md) にある。名前を書く前の判定は、`runtime/name.lyr` も使う |
| `docs/probe/lyren/` | 設計が頼る Lyren の機能を確かめるコード。Lyren を上げるときに先に動かす |
| `proof/uts/` | UTS namespace のモデルと証明。説明は [docs/uts-model.md](docs/uts-model.md) にある。`runtime/` とはまだつながっていない |
| `runtime/name.lyr` | 判定が真のときだけ `sethostname` を呼べるようにする。今の lyrun はまだ使っていない |
| `runtime/linux.lyr` | 上のファイルが使う、C の関数とメモリの扱い |
| `runtime/steps.lyr` | 各手順が、次の手順に要る線形の値を返す |
| `runtime/sys.c` | システムコール。ここは人が読んで確かめる |
| `runtime/observe.c` | lyrun を外から止めながら動かし、Namespace とホスト名にしたことを記録する |

証明と `steps.lyr` は自動ではつながっていない。手順を変えるときは両方を直す。

## 動かす

x86-64 の Linux 向け。Mac では Apple の `container` の中でテストする。
Lyren は毎日変わるので、commit を固定する。

```sh
git clone https://github.com/lyren-lang/lyren.git
cd lyren
git checkout b0a9775e83f3276d87d8909f4f0711e37ad7d04c2e8047ee10ae06dbd660970a
./x boot
export LYR=$(cat .work/boot-path)
cd ../lyrun
./test.sh
```

`test.sh` は `out/lyrun` も作る。

## まだ無いもの

cgroup、seccomp、イメージの取得、外部との通信、OCI の create / start / kill / delete。
信頼できないコードの隔離には使わない。
