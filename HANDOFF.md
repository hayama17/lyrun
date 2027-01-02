# 引き継ぎ（2027-01-02）

## 目標

`containerd` から `runc` の代わりに呼べる OCI ランタイムにする。
条件は、会話で次のように決まった。

- x86-64 の Linux だけを対象にする
- システムコールは C で書いてよい
- 関数型言語の形式的な強さ（型と証明）を活かす

## 今の状態

- `lyrun ROOTFS COMMAND` でコンテナを 1 つ起動できる
- OCI の `config.json` から `create` と `start` ができる新しい lyrun が `runtime/lyrun.lyr` にある。rootfs はまだ扱わない
- `./test.sh` は 29 項目すべて合格した。確認したのは Mac 上の `container`（Rosetta）だけで、実機の x86-64 では動かしていない
- GitHub の repo は https://github.com/hayama17/lyrun で、公開している
- 説明用のスライド: https://claude.ai/artifact/SBDkVWQHNSAQZHKqNJUhhc

構成と `LYR` の用意の仕方は [README.md](README.md) にある。
Mac でのビルドは 17 秒だった。

## containerd からの呼ばれ方

`docs/probe/` に記録がある。`spy.sh` を `ctr run --runc-binary` に渡し、本物の `runc` の前に挟んで取った。
`ctr run` が最後まで通ったときの呼ばれ方は次のとおり。どれも前に `--root R --log L --log-format json` が付く。

```
create --bundle B --pid-file P ID
start ID
kill ID 9              # ctr task kill -s KILL のときだけ
delete ID
delete --force ID      # 2 回目。コンテナはもう無いが、runc は 0 を返す
```

`state` は呼ばれなかった。

前に `runc` が失敗していたのは、テスト環境の側に 2 つ原因があったためだ。どちらも `probe.sh` で直した。

- cgroup の根元に probe のプロセスが居た。子の cgroup に移してから `containerd` を起動する
- `ctr run --rootfs` は `PATH` を渡さない。`--env` で渡す

`docs/probe/config.json` は、そのとき `ctr` が作った設定。今の lyrun と違う点は次のとおり。

- user namespace が無い。今の `lr_isolate` は必ず作る
- capability を 14 個残す。今の `lr_confine` はすべて捨てる
- マウントが 7 個ある。ほかに `maskedPaths`、`readonlyPaths`、`rlimits` も指定される
- `cgroupsPath` と、device と cpu の制限がある

## 設計

[docs/architecture.md](docs/architecture.md) の提案は採用しなかった。今の設計は [docs/runtime-design.md](docs/runtime-design.md) にある。下は、そこに至る前の提案の要点である。

- 形式モデルを主とし、lyrun をその参照実装にする
- 手順ではなく、プロセスが到達できる範囲を証明する
- `create` と `start` の間に、カーネルの実際の状態を読んで検査する

前の案は「証明した手順のリストを、そのまま実行コードにする」ことが前提だった。Lyren はリストを受け取る関数を変換できず、この案は成り立たない（E46）。

スライドは前の案のままで、更新していない: https://claude.ai/artifact/E5bdnaMvA61iJGTf4jttLL

その後、検査器やランタイムより先に、形式モデルを固めることになった。題材は UTS namespace に絞っている。

- モデルは `proof/uts/model.lyr` にある
- `launch.lyr` に P1〜P3 の証明、`demo.lyr` に例がある
- Linux の状態と操作は `linux.lyr` にまとめてある
- 起動した後に隔離が保たれる条件と破れる条件は、`after_launch.lyr` にある。説明は [docs/uts-model.md](docs/uts-model.md) にある
- 書き方は、Lyren の `.github/CONTRIBUTING.md` の「Make the shape visible」と「Read a file from top to bottom」に合わせている。`lyr fmt --check` と `lyr lint` で確かめる
- `LYR=... bash proof/uts/check.sh` で、証明と、1 行ずつ壊したモデルを確かめられる

## 次にやること

Linux のモデルを作り直している。設計と、今どこまでできたかは [docs/linux-model.md](docs/linux-model.md) にある。

Runtime と Properties まで書いた。起動が成功すれば、コンテナの Task はホストの UTS と Network の Namespace を変えられない（`theorems/launch.lyr` の `the_host_is_safe`）。

前に残していた 2 つの問いには、次のように答えた。

- コンテナの Task が届く範囲は、User Namespace の木の中の場所で定義した（`model/container.lyr` の `confined`）
- ソケットで fd を送る操作は、先に足さなくてよいと判断した。`confined` は、持っている fd について何も言わないためだ

Runtime の設計は [docs/runtime-design.md](docs/runtime-design.md) で確定した。[docs/runtime-plan.md](docs/runtime-plan.md) の段階 0 は終わり、証明は `proof/linux/runtime/` にある。段階 1 は、`create` と `start` が動くところまで終わった。残りは、`clone` と `sethostname` の照合と、実機の CI である。下の照合の手順 3〜5 も、`clone` と `sethostname` については段階 1 で行う。

今は、`runtime/` の C をモデルに照らす作業をしている。5 つの手順のうち、2 つめまで終わった。

1. 実装と同じ順序の例をモデルに作る。`examples/launch/` にある
2. 実行を外から記録する。`runtime/observe.c` と `runtime/observe.sh` にある
3. 記録をモデルの入力に変える
4. 成否、書き込み先、名前、親子の所属を照合する
5. 合成した記録で、検査そのものを試す。分離の前に書いて元に戻すものと、同じ名前を書くもの

確かめたい主張は「起動処理による名前の書き込み先に、起動前の UTS が一度も現れない」である。

その後の候補は次のとおり。どれから進めるかは決まっていない。

- PID と Mount の Namespace をモデルに足す
- `execve` と UID の対応表を足す

Lyren に欲しい機能は、GitHub の issue #1〜#11 に書いた。優先順位はラベル `priority: high`、`medium`、`low` で付けた。

## Lyren で分かったこと

- C を呼ぶプログラムでも、`env.std.fs` と `println` は使える。引数は `/proc/self/cmdline` から読む
- C を呼ぶプログラムでは、`host.exit` と `testing.suite` の main を使えない
- `ptr.from_mut` などの呼び出しがどこかに 1 つでもあると、大きなプログラムは `coda_lower` の上限に当たる。誰も呼ばない関数の中でも同じである。`runtime/linux/memory.lyr` は、そのために番地を数で扱う
- Handler の節から `fail oom` は漏らせない。節の中で `attempt` する

- C を呼ぶ Linux のプログラムでは、引数などのプロセスの機能を Lyren から使えない。`main` を C で包んで受け取っている
- C の関数が返すポインタは使えない。スライスを C に渡せるのは Apple silicon だけ
- アドレスを `i64` にすれば渡せる。`unshare` と `sethostname` は、この形で libc を直接呼んで動いた。`mount` は未確認
- `env.std.encoding.json` は x86-64 でも動き、`docs/probe/config.json` の中身を読めた。ソースに埋め込んで試したので、ファイルから読んで渡すところは未確認
- `foreign` は aarch64 の Linux に対応していない
- 型の名前とコンストラクタの名前は同じにできない
- `level` は予約語で、欄の名前に使えない
- E39 は 1 ファイルの合計で決まる。具体的な状態での計算は、小さなファイルに分ける
- 3 つ組の 2 番目と 3 番目は `m.1.0` と `m.1.1` で取り出す
- 証明用の方言では、等しさの判定に `env.std.proof.set.by_codes` を使うと、展開が重くて検査の上限（E39）に当たった。`proof/uts/linux.lyr` の `task_decided` のように場合分けで書くと通る
- 操作で場合分けする証明は、主張に「操作後の状態」が何度も出ると上限（E39）に当たる。主張を引数に取る補題（`linux.lyr` の `after_any_call`）で 1 回だけ場合分けすると通る。上限はファイルごとなので、ファイルを分けても下がる
- E39 の 8 MB には、読み込んだ先をたどった全ファイルの、定理の文面と `opaque` でない定義が入る。1 つの補題のために大きいファイルを読み込むと、それだけで上限に近づく。よく使う補題は小さいファイルに置く
- `evaluate_syscall` を含む証明が E39 になったら、`evaluate_syscall` と主張を変数にした補題を別ファイルで証明し、最後に当てはめる（`proofs/confinement/gather.lyr`）
- E39 の上限は、検査器の中で固定されている。変えるフラグは無い。証明の記録は 8 MB、実行は 750 億命令である
- 状態はレコードなので、更新を入れ子にすると展開が掛け算で増える。遷移後の状態は変数にし、`apply_all now ops = later` という等式で渡すと通る
- 具体的な `evaluate_syscall` を含む型は、展開すると重い。コンストラクタが 1 つの型で包むと、中を展開せずに比べられる（`proofs/calls/bounds.lyr` の `sealed`）
- 型の宣言の中で `opaque` な定義を使うと、E58 になる。`nat_decided` のように、内側で使っている関数でも同じである。その関数を型の引数に出すと通る（`model/history.lyr` の `call_transition_from_evaluator`）
- 証明用の方言では、同じフォルダのファイルを `let env.ファイル名.(...)` で読み込める。`.config.lyr` を置くと、`let env.package.フォルダ.ファイル名.(...)` でほかのフォルダからも読める
- 証明用の方言でコンストラクタに暗黙の引数を書くときは、型のパラメータから順に全部書く
- `let {pub} t : type 0 := (| c i32)` と書くと、`c` は外から見えない
- 中身が `i32` だけの型はコピーされる。1 回だけ使わせるには `linear` を付ける
- `(linear (c n))` のような入れ子のパターンは未対応。`match` で 2 段に分ける
- `check --dependent` の証明から実行コードへの変換は、純粋な計算しか扱えない。そのため証明と `steps.lyr` は手で揃えている

## テスト環境の癖

- Apple の `container` は `/proc` の一部を隠す。そのままでは、中で新しい `proc` をマウントできない。`--cap-add ALL` を付け、先に覆いを `umount` する（`runtime/check.sh`）
- `--arch amd64` のコンテナでは `strace` が働かない。`--arch arm64 --rosetta` のコンテナなら、amd64 の lyrun がカーネルに出す syscall を `ptrace` で見られる
- Rosetta には `close_range` が無い。`/proc/self/fd` を辿って代わりにしている
- `container` のサービスは、この作業のために起動したまま残してある
