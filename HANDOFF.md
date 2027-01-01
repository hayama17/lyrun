# 引き継ぎ（2027-01-01）

## 目標

`containerd` から `runc` の代わりに呼べる OCI ランタイムにする。
条件は、会話で次のように決まった。

- x86-64 の Linux だけを対象にする
- システムコールは C で書いてよい
- 関数型言語の形式的な強さ（型と証明）を活かす

## 今の状態

- `lyrun ROOTFS COMMAND` でコンテナを 1 つ起動できる。`create` / `start` などはまだ無い
- `./test.sh` は 21 項目すべて合格した。確認したのは Mac 上の `container --arch amd64`（Rosetta）だけで、実機の x86-64 では動かしていない
- GitHub の repo は https://github.com/hayama17/lyrun で、公開している
- 説明用のスライド: https://claude.ai/artifact/SBDkVWQHNSAQZHKqNJUhhc

構成と `LYR` の用意の仕方は [README.md](README.md) にある。
ビルド済みの `lyr` は次の一時フォルダにもある。消えていたら README の手順で作り直す。Mac でのビルドは 17 秒だった。

```
/private/tmp/claude-501/s/495823933983/scratchpad/lyren-src/.work/boot.Ywcc8unZ/lyr
```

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

[docs/architecture.md](docs/architecture.md) に提案がある。採用するかは、まだ決まっていない。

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

Objects、State、`well_formed`、Access Control、Operational Semantics まで書いた。

次は Runtime と Properties を書く。最初に決めるのは次の 2 つである。

- コンテナの Task が届く範囲を、どう定義するか。`proofs/holding.lyr` の `holds_together` は、動いている Task をすべて含む集合しか扱えない
- ソケットで fd を送る操作を、先に足すか

## Lyren で分かったこと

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
- E39 の上限は、検査器の中で固定されている。変えるフラグは無い。証明の記録は 8 MB、実行は 750 億命令である
- 状態はレコードなので、更新を入れ子にすると展開が掛け算で増える。遷移後の状態は変数にし、`apply_all now ops = later` という等式で渡すと通る
- 具体的な `step` を含む型は、展開すると重い。コンストラクタが 1 つの型で包むと、中を展開せずに比べられる（`proofs/calls/bounds.lyr` の `sealed`）
- 型の宣言の中で `elim` を使う関数を呼ぶと、E58 になることがある。その関数を型の引数に出すと通る（`model/history.lyr` の `moves_by`）
- 証明用の方言では、同じフォルダのファイルを `let env.ファイル名.(...)` で読み込める。`.config.lyr` を置くと、`let env.package.フォルダ.ファイル名.(...)` でほかのフォルダからも読める
- 証明用の方言でコンストラクタに暗黙の引数を書くときは、型のパラメータから順に全部書く
- `let {pub} t : type 0 := (| c i32)` と書くと、`c` は外から見えない
- 中身が `i32` だけの型はコピーされる。1 回だけ使わせるには `linear` を付ける
- `(linear (c n))` のような入れ子のパターンは未対応。`match` で 2 段に分ける
- `check --dependent` の証明から実行コードへの変換は、純粋な計算しか扱えない。そのため証明と `steps.lyr` は手で揃えている

## テスト環境の癖

- Apple の `container` は `/proc` の一部を隠す。そのままでは、中で新しい `proc` をマウントできない。`--cap-add ALL` を付け、先に覆いを `umount` する（`runtime/check.sh`）
- Rosetta には `close_range` が無い。`/proc/self/fd` を辿って代わりにしている
- `container` のサービスは、この作業のために起動したまま残してある
