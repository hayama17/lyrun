# lyrun の Runtime の実装計画

[runtime-design.md](runtime-design.md) の設計を、段階に分けて実装する。
各段階は、終わったところで `test.sh` がすべて通る状態にする。

| 段階 | 終わると言えること | 先に要る段階 |
| --- | --- | --- |
| 0 試作を取り込む | 定理がリポジトリの中で検査される | なし |
| 1 最小の create と start | 検証したプログラムが実際の Linux で動き、`clone` と `sethostname` がモデルと合う | 0 |
| 2 仮定を証明に置き換える | 定理を、実装が行う操作に当てはめられる | 0 |
| 3 rootfs と権限を移す | 消した lyrun にできたことが、すべてできる | 1、2 |
| 4 照合を広げる | 段階 2 と 3 で足した操作でも、モデルと Linux の食い違いを見つけられる | 3 |
| 5 OCI のコマンドをそろえる | `containerd` から呼べる | 3 |
| 6 Mount をモデルに足す | ホストのファイルからの隔離を、証明の対象にできる | 2 |

段階 1 と 2 は、同時に進められる。

## 段階 0: 試作を取り込む

- [x] Lyren の commit を `b0a9775e` に上げる。今のテストがすべて通ることを確かめる
- [x] Runtime Model、証明、`programs.lyr` を `proof/linux/runtime/` に置く。Linux Model と同じパッケージに入れ、写しは作らない
- [x] 定義を壊して証明が落ちることを確かめる試験を `proof/linux/check.sh` に足す
- [x] Lyren の技術検証を `docs/probe/lyren/` に移し、`test.sh` とは別に動かせるようにする

**完了の条件**: `safe_on_linux` と、`run` まで到達する例が、`test.sh` で検査される。

初めの計画から 2 つ変えた。

- 使う宣言だけを写す道具は移さなかった。`b0a9775e` では、すべての証明がそのまま上限に収まる。
- 共有したプログラムとの一致の証明は無くした。検証するプログラムを `programs.lyr` から直接作るので、比べる相手が無い。

Lyren を上げる変更と、証明を足す変更は、別の PR に分ける。

## 段階 1: 最小の create と start

対象は User、UTS、Network の Namespace と、ホスト名だけにする。rootfs は扱わない。

- [x] 名前を書く前の判定を、証明と実行で共有する。命令 `check_name` と、関門 `runtime/child/name.lyr` を足した
- [x] 判定を省略できないことを、証明と、ビルドの試験の両方で確かめる
- [x] `config.json` を読み、対応しない設定を理由付きで拒否する
- [x] `perform` を作る
- [x] create、子、start の Handler を作る
- [x] 管理ディレクトリ、起動の許可、FIFO を作る。所有者と権限の判定は、`runtime/linux/stat.lyr` にある
- [x] 記録の Handler で、設定の組み合わせごとに命令列を確かめる
- [x] 失敗を注入する Handler で、全命令の失敗を試す
- [x] 2 つの start を同時に呼び、片方だけが成功することを試す
- [x] start が `execve` の失敗を知り、成功を確かめてから終わるようにする。方法は設計書の「start が実行の成功を確かめる方法」に書いた
- [x] `clone` と `sethostname` を、実際の Linux と照合する。下の節に書いた
- [x] 実機の x86-64 で動かす CI を足す。`.github/workflows/test.yml` にある

**完了の条件**

- `create` が終わった後も、子は start を待っている。
- `start` の後、コンテナのプログラムが指定した名前を見る。ホスト名は変わらない。
- どの命令が失敗しても、`run` に進まない。
- `create` が失敗したら、子のプロセスも管理ディレクトリも残らない。
- 判定が真でない子は、名前を書かない。`clone` のフラグを間違えた場合も同じである。
- `execve` が失敗したら、start は理由を出して失敗する。
- 子が `execve` の前に死んだら、start は成功と報告しない。区別できない場合が残るなら、どう報告するかを文書に書く。
- `clone` と `sethostname` の記録が、実機の x86-64 でもモデルと合う。合成した 2 つの誤った記録は拒否される。

### clone と sethostname の照合

モデルの土台になる 2 つの syscall は、最初に動く lyrun で照合を始める。食い違いがあれば、段階 2 で操作を足す前に分かる。

- [x] `observe.c` を、`create` と子の記録に使えるようにする
- [x] 記録をモデルの入力に変え、`clone` と `sethostname` の 1 回ごとの前後を比べる
- [x] `clone`: 子の User、UTS、Network の Namespace が新しく、親の所属は変わらない。新しい UTS を所有するのは、新しい User Namespace である
- [x] `sethostname`: 子の UTS の名前だけが変わり、ホストの UTS の名前は変わらない
- [x] 合成した記録で、照合そのものを試す。分離の前に書いて元に戻すものと、同じ名前を書くものを使う
- [x] Mac 上の `container` で動かす
- [x] 実機の x86-64 の CI で動かす

照合の方法と、分かった違いは [linux-model.md](linux-model.md) の「実装の記録と、モデルとの照合」に書いた。

古い `lyrun ROOTFS COMMAND` は、段階 2 の途中で消した。今の lyrun は、段階 3 で足した `runtime/child/root.lyr` で rootfs に切り替える。

## 段階 2: 仮定を証明に置き換える

上から順に進める。設計は、[設計書](runtime-design.md)の「命令の意味は syscall の列である」と「`run` の直前と、`execve` の後」にある。

- [x] 普通のファイルと FIFO を開く操作 `open_other` を足す。close-on-exec の指定も持つ
- [x] uid の対応表を、User Namespace とは別の表として足す。書き込みは 1 つの User Namespace につき 1 度だけ成功する。`CAP_SETUID` と `CAP_SETFCAP` も足す
- [x] `setresuid` を足す。対応表に無い uid は拒む。root から離れると capability が消えることも含める
- [x] `execve` を足す。`no_new_privs`、bounding、inheritable、ambient、fd が閉じることを含める。GID の影響は Environment から与える
- [x] 16 個の命令の意味を、syscall の列に差し替える。途中での失敗と、途中の死も、同じ列から決める
- [x] `lock_down` で、capability を上限まで落とす。上限は、root なら全部、そうでなければ空である
- [x] uid の対応表について、判定を共有する。子が `hear_mapped` で読み、`runtime/decisions/users.lyr` の `is_the_line` で判定する
- [x] `run` の直前の `no_new_privs` と capability について、判定を共有する。判定が真なら上限を超えないことは、`a_program_stays_in_the_limit` で証明してある
- [x] `execve` を呼ぶときに、隔離、権限、ユーザーがそろっていることを、lyrun の実行全体について証明する。`ready_at_execve` にある

パイプを作る操作は足さない。lyrun は、最初の命令より前にパイプを作るためである。

**完了の条件**

- 定理の内部の仮定のうち、lyrun のプロセス自身の操作から「何でもよい到達」が消える。命令の合間に、ほかのプロセスはモデルのどの syscall を呼んでもよい。
- 対応表の 2 度目の書き込みは、中身が同じでも失敗する。
- 命令が途中で失敗したとき、それまでの syscall の効果が残った状態から、後始末が始まる。
- `run` の直前の判定を弱めると、`execve` の後の権限についての証明が落ちる。

内部に残る仮定は次の 3 つになる。

- 起動前の状態が `well_formed` である
- 起動の許可とメッセージは、lyrun のプロセスだけが動かす
- プロセスと Task の対応は変わらない

Linux Model と実際の Linux の一致は、定理の内部の仮定ではない。実装全体の信頼境界にあり、証明では無くせない。
両者の一覧は、[設計書](runtime-design.md)の「定理の内部の仮定と、信頼境界」にある。

操作は 1 つずつ足す。足すたびに、操作が Linux の意味として妥当かを見直す。
既存の定理を弱める必要が出たら、理由と影響範囲を示してから進める。
検査器の上限を、分割しても超えるときは、設計の見直しに戻る。

## 段階 3: rootfs と権限を移す

足す条件は、設計書の「崩れ方で確かめ方を変える」の表で分けてから、`container_ready` の項目にする。

- [x] Mount、PID、IPC の Namespace を `spawn` に足す
- [x] rootfs に切り替える。`runtime/child/root.lyr` にあり、テストだけで確かめている
- [x] 切り替えを独立した命令 `switch_root` にする。切り替えの前に準備ができたと伝えないことを証明する
- [x] `config.json` の capability を受け付け、段階 2 の上限に使う。受け付ける形は、[設計書](runtime-design.md)の「`run` の直前と、`execve` の後」にある
- [x] 余分な fd を閉じる処理を `run` に入れる。3 番以降に close-on-exec を付け、`execve` で閉じる
- [x] `run` の直前に、fd を読み直す検査を足す
- [x] `execve` を呼ぶときに 3 番以降がすべて閉じる状態であることを、lyrun の実行全体について証明し、`container_ready` の項目にする
- [ ] 「設定に名前があるときだけ `set_name` を行う」ことを証明する
- [x] `runtime/main.lyr`、`runtime/steps.lyr`、`runtime/sys.c`、`proof/launch.lyr` を消す
- [x] `proof/uts/` を消す

**完了の条件**: 古い lyrun のテストにあった次の項目が通る。元のテストは、commit `d5ae6c7` の `runtime/check.sh` にある。

- コンテナのプロセスが PID 1 になり、ホストのプロセスとファイルが見えない
- マウントは rootfs、`/proc`、`/dev` と、その中の 4 つのデバイスだけである
- effective と bounding の capability が、設定した上限に収まる。`no_new_privs` が付く
- 新しくマウントできない。ネットワークのインターフェースは `lo` だけである
- 余分な fd がプログラムに渡らない
- rootfs が無ければ失敗する

rootfs の切り替えは Linux Model に無い。この段階では、テストだけで確かめていると文書に書く。

## 段階 4: 照合を広げる

段階 1 の照合を、段階 2 で Linux Model に足した操作に広げる。

- [ ] ファイルと FIFO を開く操作と、閉じる操作を照合する
- [ ] uid の対応表の書き込みを照合する
- [ ] `execve` の後の capability と fd を照合する
- [ ] 失敗を注入した実行も照合する

**完了の条件**: プログラムの全命令について、成功と失敗の記録がモデルと合う。操作ごとに合成した誤った記録が拒否される。

## 段階 5: OCI のコマンドをそろえる

- [x] `state`、`kill`、`delete` を足す
- [x] pidfd と開始時刻で、別のプロセスに signal を送らないようにする
- [x] `containerd` が渡す `--root`、`--log`、`--bundle`、`--pid-file` を受け付ける
- [x] User Namespace を使う設定で、`containerd` から起動する。`runtime/tests/containerd.sh` で確かめる
- [x] `ctr` が求める `mounts`、`maskedPaths`、`readonlyPaths` に対応する。ホストのフォルダの bind は、段階 6 まで断る
- [x] `rlimits` と `additionalGids` に対応する
- [x] cgroup v2 に、OCI の仕様どおりに対応する
- [x] `ctr` がイメージから作る設定のまま、`--uidmap` を付けて起動する

**完了の条件**: `containerd` から、1 つのコンテナを作成、起動、停止、削除できる。

## 段階 6: Mount をモデルに足す

- [ ] マウント、root と cwd を Linux Model に足す。Mount Namespace は、段階 3 で所有者だけを足した
- [ ] ホストのファイルに届かないことを、定理として書く
- [ ] rootfs の切り替えの命令に、モデルの意味を与える

**完了の条件**: 明示して渡したもの以外のホストのファイルに、コンテナの Task が届かないことを証明する。

この段階は大きい。始める前に、別の設計書を書く。

## 進めるときの決まり

- Lyren を上げるときは、段階 0 で移す技術検証を先に動かす。拒否されるはずのものが通ったら、設計を簡単にできるか調べる。
- 設計は、必要なら変えてよい。ただし、既存の定理を弱めるか、信頼する仮定を足すときは、変える前に理由と影響範囲を示す。仮定は、定理の内部のものか、信頼境界のものかを書き分ける。
- プログラムを変えたら、`programs.lyr` だけを直す。証明と実行の両方が、それに従う。
- 実行時検査を足すときは、設計書の「安全性の判定を共有する」に従う。判定した時点の条件と、後まで保たれる性質を、別の定理にする。
- 危険な操作を足すときは、その操作に至るすべての経路で検査を省略できないことも証明する。実行側では、判定が返す値なしに呼べない形にする。
- 命令を足すときは、前提と与える事実、Linux Model での意味、Handler、失敗の試験を同時に足す。
