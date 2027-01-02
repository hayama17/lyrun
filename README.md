# lyrun

起動の手順を [Lyren](https://github.com/lyren-lang/lyren) で証明する、小さなコンテナランタイム。
システムコールは、Lyren から libc の関数を直接呼ぶ。

```
lyrun create ID BUNDLE
lyrun start ID
```

`BUNDLE` は、OCI の `config.json` があるフォルダである。rootfs への切り替えはまだ無い。

| 場所 | 役割 |
| --- | --- |
| `proof/linux/` | Linux のオブジェクト、権限、syscall のモデル。説明は [docs/linux-model.md](docs/linux-model.md) にある。作りかけで、いずれ `proof/uts/` を置き換える |
| `proof/linux/runtime/` | create、子、start のプログラムと、その証明。設計は [docs/runtime-design.md](docs/runtime-design.md) にある。命令の並びと、名前を書く前の判定は、`runtime/` も同じファイルを読む |
| `docs/probe/lyren/` | 設計が頼る Lyren の機能を確かめるコード。Lyren を上げるときに先に動かす |
| `proof/uts/` | UTS namespace のモデルと証明。説明は [docs/uts-model.md](docs/uts-model.md) にある。`runtime/` とはまだつながっていない |
| `runtime/lyrun.lyr` | lyrun の入口。ファイルの分け方は[設計書](docs/runtime-design.md)の「全体の構成」にある |
| `runtime/creator.lyr`、`child.lyr`、`starter.lyr` | create、子、start が、命令ごとに何をするか |
| `runtime/child/` | 子だけができる操作。判定が真のときだけ `sethostname` を呼べる |
| `runtime/linux/` | C の関数を包む部品 |
| `runtime/observe.c` | lyrun を外から止めながら動かし、Namespace とホスト名にしたことを記録する |
| `proof/linux/records/` | その記録が、Linux のモデルと合うことを確かめる |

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

同じ `test.sh` が、push と pull request のたびに、GitHub Actions の x86-64 の Linux でも動く。

`test.sh` は、x86-64 の Linux で動く lyrun を `out/lyrun` に作る。

## まだ無いもの

cgroup、seccomp、イメージの取得、外部との通信、OCI の state / kill / delete。
rootfs への切り替え、capability の削除、余分な fd を閉じる処理もまだ無い。
信頼できないコードの隔離には使わない。
