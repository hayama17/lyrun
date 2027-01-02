# lyrun

起動の手順を [Lyren](https://github.com/lyren-lang/lyren) で証明する、小さなコンテナランタイム。
システムコールは、Lyren から libc の関数を直接呼ぶ。

```
lyrun create ID BUNDLE
lyrun start ID
lyrun state ID
lyrun kill ID [SIGNAL]
lyrun delete [--force] ID
```

`runc` と同じ `--root`、`--log`、`--log-format`、`create` の `--bundle` と `--pid-file` も受け付ける。

`BUNDLE` は、OCI の `config.json` があるフォルダである。`root.path` が `/` 以外なら、コンテナはその rootfs に切り替わる。

| 場所 | 役割 |
| --- | --- |
| `proof/linux/` | Linux のオブジェクト、権限、syscall のモデル。説明は [docs/linux-model.md](docs/linux-model.md) にある |
| `proof/linux/runtime/` | create、子、start のプログラムと、その証明。設計は [docs/runtime-design.md](docs/runtime-design.md) にある。命令の並びと、名前を書く前の判定は、`runtime/` も同じファイルを読む |
| `docs/probe/lyren/` | 設計が頼る Lyren の機能を確かめるコード。Lyren を上げるときに先に動かす |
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
git checkout b79277cafed9920b632fcc567d36434ae7c4774e33f056988cb1e5e04a6ed0c7
./x boot
export LYR=$(cat .work/boot-path)
cd ../lyrun
./test.sh
```

同じ `test.sh` が、push と pull request のたびに、GitHub Actions の x86-64 の Linux でも動く。

`test.sh` は、x86-64 の Linux で動く lyrun を `out/lyrun` に作る。

## まだ無いもの

cgroup、seccomp、イメージの取得、外部との通信、ホストのフォルダの bind。
`containerd` からは、User Namespace を使い、lyrun が対応する項目だけの設定で起動できる。`ctr` が自分で作る設定では、まだ起動できない。
rootfs に切り替わることは、証明ではなくテストで確かめている。コンテナの root が持つ capability は、`config.json` の `capabilities` にあるものだけである。
信頼できないコードの隔離には使わない。
