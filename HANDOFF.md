# 引き継ぎ（2027-01-02）

## 目標

`containerd` から `runc` の代わりに呼べる OCI ランタイムにする。
条件は、会話で次のように決まった。

- x86-64 の Linux だけを対象にする
- システムコールは C で書いてよい
- 関数型言語の形式的な強さ（型と証明）を活かす

## 今の状態

- OCI の `config.json` から `create`、`start`、`state`、`kill`、`delete` ができる。`containerd` からも呼べて、`ctr run --uidmap --gidmap` でイメージを起動できる。入口は `runtime/lyrun.lyr` である。rootfs には `runtime/child/root.lyr` で切り替える
- 古い `lyrun ROOTFS COMMAND` は消した。その C は、commit `d5ae6c7` の `runtime/sys.c` で読める
- `./test.sh` は 32 項目すべて合格した。Mac 上の `container`（Rosetta）と、GitHub Actions の x86-64 の Linux の両方で動かしている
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

- user namespace が無い。今の lyrun は、設定に無ければ断る
- capability を 14 個残す。lyrun は、`bounding`、`effective`、`permitted` が同じ指定だけを受け付ける
- マウントが 7 個ある。ほかに `maskedPaths`、`readonlyPaths`、`rlimits` も指定される
- `cgroupsPath` と、device と cpu の制限がある

## 設計

[docs/architecture.md](docs/architecture.md) の提案は採用しなかった。今の設計は [docs/runtime-design.md](docs/runtime-design.md) にある。下は、そこに至る前の提案の要点である。

- 形式モデルを主とし、lyrun をその参照実装にする
- 手順ではなく、プロセスが到達できる範囲を証明する
- `create` と `start` の間に、カーネルの実際の状態を読んで検査する

前の案は「証明した手順のリストを、そのまま実行コードにする」ことが前提だった。Lyren はリストを受け取る関数を変換できず、この案は成り立たない（E46）。

スライドは前の案のままで、更新していない: https://claude.ai/artifact/E5bdnaMvA61iJGTf4jttLL

その後、検査器やランタイムより先に、形式モデルを固めた。UTS namespace だけを扱う最初のモデル `proof/uts/` は、`proof/linux/` に置き換えて消した。

証明の書き方は、Lyren の `.github/CONTRIBUTING.md` の「Make the shape visible」と「Read a file from top to bottom」に合わせている。`lyr fmt --check` と `lyr lint` で確かめる。

## 次にやること

Linux のモデルを作り直している。設計と、今どこまでできたかは [docs/linux-model.md](docs/linux-model.md) にある。

Runtime と Properties まで書いた。起動が成功すれば、コンテナの Task はホストの Namespace を、どの種類でも変えられない（`theorems/launch.lyr` の `the_host_is_safe`）。

前に残していた 2 つの問いには、次のように答えた。

- コンテナの Task が届く範囲は、User Namespace の木の中の場所で定義した（`model/container.lyr` の `confined`）
- ソケットで fd を送る操作は、先に足さなくてよいと判断した。`confined` は、持っている fd について何も言わないためだ

Runtime の設計は [docs/runtime-design.md](docs/runtime-design.md) で確定した。[docs/runtime-plan.md](docs/runtime-plan.md) の段階 0 は終わり、証明は `proof/linux/runtime/` にある。段階 1 は、`create` と `start` が動き、`clone` と `sethostname` をモデルと照合し、実機の x86-64 の CI で動かすところまで終わった。段階 2 では、Linux Model に `open_other`、uid の対応表、`setresuid`、`prctl`、`execve` を足した。命令の意味も syscall の列に差し替えた。`lock_down` は、root でない uid の capability を空にする。uid の対応表は、子が `hear_mapped` で判定する。`run` の直前の判定も共有した。`execve` を呼ぶときに隔離、権限、ユーザーがそろっていることは、`ready_at_execve` で証明した。段階 2 は終わった。段階 3 では、capability、余分な fd、Mount・PID・IPC の Namespace、rootfs への切り替えまで動く。切り替えを独立した命令にして証明に入れることは、まだである。

照合の方法は [docs/linux-model.md](docs/linux-model.md) の「実装の記録と、モデルとの照合」にある。

その後は、Mount の中身をモデルに足す。

Lyren に欲しい機能は、GitHub の issue #1〜#13 に書いた。優先順位はラベル `priority: high`、`medium`、`low` で付けた。

## Lyren で分かったこと

- x86-64 の Linux で C を呼ぶプログラムをビルドすると、Lyren がすぐに `cc` でリンクする。Mac ではオブジェクトが出る。CI では `.github/bin/cc` と `.github/bin/lyr` で、オブジェクトを取り出している
- C を呼ぶプログラムでも、`env.std.fs` と `println` は使える。引数は `/proc/self/cmdline` から読む
- C を呼ぶプログラムでは、`host.exit` と `testing.suite` の main を使えない
- `ptr.from_mut` などの呼び出しがどこかに 1 つでもあると、大きなプログラムは `coda_lower` の上限に当たる。誰も呼ばない関数の中でも同じである。`runtime/linux/memory.lyr` は、そのために番地を数で扱う
- Handler の節から `fail oom` は漏らせない。節の中で `attempt` する

- C の関数が返すポインタは使えない。スライスを C に渡せるのは Apple silicon だけ
- アドレスを `i64` にすれば渡せる。`unshare` と `sethostname` は、この形で libc を直接呼んで動いた。`mount` は未確認
- `env.std.encoding.json` は x86-64 でも動き、`docs/probe/config.json` の中身を読めた。ソースに埋め込んで試したので、ファイルから読んで渡すところは未確認
- `foreign` は aarch64 の Linux に対応していない
- 型の名前とコンストラクタの名前は同じにできない
- `level` は予約語で、欄の名前に使えない
- E39 は 1 ファイルの合計で決まる。具体的な状態での計算は、小さなファイルに分ける
- 3 つ組の 2 番目と 3 番目は `m.1.0` と `m.1.1` で取り出す
- 証明用の方言では、等しさの判定に `env.std.proof.set.by_codes` を使うと、展開が重くて検査の上限（E39）に当たった。`proof/linux/model/objects.lyr` の `task_decided` のように書くと通る
- 操作で場合分けする証明は、主張に「操作後の状態」が何度も出ると上限（E39）に当たる。主張を引数に取る補題（`proofs/calls/each_call.lyr` の `for_each_call`）で 1 回だけ場合分けすると通る。上限はファイルごとなので、ファイルを分けても下がる
- E39 の 8 MB には、読み込んだ先をたどった全ファイルの、定理の文面と `opaque` でない定義が入る。1 つの補題のために大きいファイルを読み込むと、それだけで上限に近づく。よく使う補題は小さいファイルに置く
- `evaluate_syscall` を含む証明が E39 になったら、`evaluate_syscall` と主張を変数にした補題を別ファイルで証明し、最後に当てはめる（`proofs/confinement/gather.lyr`）
- E39 の上限は、検査器の中で固定されている。変えるフラグは無い。実行は 3200 億命令である
- 場合分けは `match` か、パターンを並べた関数で書く。`elim` は、等式で移す定義と、履歴についての帰納法に残した
- パターンの中の名前が、import したコンストラクタと同じだと E76 になる。import し忘れたコンストラクタは変数として読まれ、E74 になる
- 主張が場合ごとに変わる証明では、`_` で残りをまとめられない。コンストラクタを全部書く
- 結果の型にだけ現れる暗黙の引数は推論されない（E36）。`absurd` の主張は書く。同じ主張を何度も書くときは、主張を変数にした補題に分ける（`proof/linux/runtime/acting.lyr` の `who_confines`）
- 識別子の比較（`proof/linux/model/objects.lyr` の `task_decided` など）をパターンで書くと、多くの証明が E39 になる。ここは `elim` のままにする
- 状態はレコードなので、更新を入れ子にすると展開が掛け算で増える。遷移後の状態は変数にし、`apply_all now ops = later` という等式で渡すと通る
- 具体的な `evaluate_syscall` を含む型は、展開すると重い。コンストラクタが 1 つの型で包むと、中を展開せずに比べられる（`proofs/calls/bounds.lyr` の `sealed`）
- 型の宣言の中で `opaque` な定義を使うと、E58 になる。`nat_decided` のように、内側で使っている関数でも同じである。その関数を型の引数に出すと通る（`model/history.lyr` の `call_transition_from_evaluator`）
- 証明用の方言では、同じフォルダのファイルを `let env.ファイル名.(...)` で読み込める。`.config.lyr` を置くと、`let env.package.フォルダ.ファイル名.(...)` でほかのフォルダからも読める
- 証明用の方言でコンストラクタに暗黙の引数を書くときは、型のパラメータから順に全部書く
- `let {pub} t : type 0 := (| c i32)` と書くと、`c` は外から見えない
- 中身が `i32` だけの型はコピーされる。1 回だけ使わせるには `linear` を付ける
- `(linear (c n))` のような入れ子のパターンは未対応。`match` で 2 段に分ける
- `check --dependent` の証明から実行コードへの変換は、純粋な計算しか扱えない

## テスト環境の癖

- Apple の `container` は `/proc` の一部を隠す。そのままでは、中で新しい `proc` をマウントできない。`--cap-add ALL` を付け、先に覆いを `umount` する（`runtime/observe.sh`）
- `--arch amd64` のコンテナでは `strace` が働かない。`--arch arm64 --rosetta` のコンテナなら、amd64 の lyrun がカーネルに出す syscall を `ptrace` で見られる
- Rosetta には `close_range` が無い。`/proc/self/fd` を辿れば代わりになる
- `container` のサービスは、この作業のために起動したまま残してある
