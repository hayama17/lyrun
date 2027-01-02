# lyrun の Runtime の設計

2027-01-02 に確定した設計。[architecture.md](architecture.md) の提案を置き換える。
進め方は [runtime-plan.md](runtime-plan.md) に、Linux の形式モデルは [linux-model.md](linux-model.md) に書いた。

証明は `proof/linux/runtime/` に、技術検証は [docs/probe/lyren/](probe/lyren/README.md) にある。
実行側は `runtime/` にある。計画の段階 1 の `create` と `start` が動く。残りは [runtime-plan.md](runtime-plan.md) に書いた。

## 決めたこと

1. 外からの入力は OCI Runtime Spec の `config.json` だけにする。
2. 起動処理を、プロセスごとの**プログラム**として定義する。プログラムは命令を並べたデータである。
3. プログラムの定義は 1 つのファイルに置く。証明と実行の両方が、そのファイルを読む。
4. 証明側は、プログラムを Linux Model の上で検証する。Linux Model は今のまま保ち、足りない操作だけを足す。
5. 実行側は、1 つの effect `act` と、役割ごとの Handler でプログラムを動かす。コード生成器は作らない。
6. syscall は Lyren から発行する。自作の C は置かない。
7. 実行時検査もプログラムの命令にする。検査に失敗したときの動きも、検証の対象になる。
8. デーモンを持たない。`create` と `start` は別のプロセスとして始まり、仕事が済むと終わる。
9. 最初のリリースは、新しい User Namespace を必須にする。
10. 安全性の判定は、証明と実行で同じ関数を使う。次の節の原則に従う。

## 設計原則: 安全性の判定を共有する

目指すのは、外からの入力や途中の処理が正しいことに、安全性が頼りすぎない構造である。
`config.json` の解釈や起動手順の生成を間違えても、必要な条件が成り立たなければ、危険な操作は実行できないようにする。

実行時検査を足すときは、可能な限り次の順で作る。

1. 安全性の条件を、Linux Model の上の命題として書く。
2. 観測した値から判定する純粋関数を書く。観測は、この関数の外で行う。
3. 判定が真なら命題が成り立つことを証明する。正しい状態を拒否しないことも証明する。
4. 実行側も、同じ関数で判定する。

Linux Model に意味の無い条件は、この形にできない。その検査は「検証済み」と呼ばず、テストで確かめていると書く。

最初の例は、ホスト名を書く前の判定 `may_rename` である。経緯は [shared-decisions.md](shared-decisions.md) に書いた。

```lyren
| same both not maker own owner below ->
  both (not (same own maker)) (both (not below) (same owner own))
```

`maker` は作成側の User Namespace、`own` は子の User Namespace、`owner` は子の UTS を所有する User Namespace を指す。
`below` は、`maker` の親が `own` かその下にあることを指す。

### 瞬間の条件と、保たれる性質

判定が成功したことと、後の操作が安全であることは、別の定理に分けた。

| | 瞬間の条件 | 保たれる性質 |
| --- | --- | --- |
| 内容 | UTS の所有者は `own` である。`maker` は `own` でも、その下でもない | Task は `own` の下に隔離されている。`maker` はその外にいる |
| いつ成り立つか | 判定した時点 | 判定した時点と、その後のすべての時点 |
| 定義 | `own_name_now`（`decisions/look.lyr`） | `has_its_own_name`（`decisions/lasting.lyr`） |
| 定理 | `yes_is_right`、`right_is_yes` | `a_yes_gives_it`、`it_lasts` |

- `own_name_now` は、後の時点では使わない。Task が自分で Namespace を変えると、崩れることがあるためだ。
- `has_its_own_name` は、だれが何をしても保たれる。`confinement_lasts` から導いた。
- `own` と `owner` と `below` は、別々の syscall で読む。読む間に状態が変わってもよい形で証明した。
- `it_spares_the_maker` は、この性質を持つ Task の書き込みについての定理である。作成側と、その祖先が所有する UTS は変わらない。

### 検査を省略できないこと

証明と実行の両方で、別々に防ぐ。

| 場所 | 防ぎ方 |
| --- | --- |
| 証明 | `verify` を通る**すべての**プログラムについて、`set_name` を行おうとするプロセスは判定済みであると証明した。途中の失敗や、どの順番で進んだ場合も含む。定理は `every_name_was_checked` である |
| 実行 | `sethostname` を呼ぶ関数は、判定が真のときだけ得られる値 `own_name` を求める。この値は、`runtime/child/name.lyr` の外では作れない |

実行側の関門は、プログラムや `config.json` が間違っていても働く。次の書き方がビルドで落ちることを、`runtime/tests/check.sh` で確かめている。

- `own_name` を自分で作る
- 別のモジュールで、違う型の `sethostname` を束縛する
- `runtime/linux/` の中の `syscall` を使う
- 子がファイルに書く。`/proc/sys/kernel/hostname` への書き込みでも、名前は変わるためだ
- FIFO でもパイプでもない fd に書く

`runtime/child/` の中の操作は、`child.lyr` からしか呼べない。Lyren の公開範囲 `{super}` で絞っている。
ただし、C の関数を同じ型で束縛すれば、別のモジュールからでもビルドが通り、この関門は迂回できる。
そこで、束縛の一覧を `runtime/tests/bindings.txt` に置き、`check.sh` で実際のコードと比べる。一覧に足すときは、人が読んで確かめる。

## 全体の構成

```mermaid
flowchart TD
  config["config.json"] --> request["request<br>対応する設定だけを型付きで表す"]
  request -->|"名前の指定があるか"| shared["programs.lyr<br>命令と 3 本のプログラム"]

  subgraph proof["証明（dependent 方言）"]
    verify["verify<br>1 本ずつの検査"] --> runtime_model["Runtime Model<br>プロセスの合成と、起動の許可"]
    runtime_model --> theorem["定理 safe"]
    linux_model["Linux Model"] --> theorem
  end

  subgraph native["実行（full 方言）"]
    table["プログラムを読む関数"] --> perform["perform<br>effect act を起こす"]
    perform --> real["役割ごとの Handler<br>syscall を発行"]
    perform --> record["試験用の Handler<br>記録と、失敗の注入"]
  end

  shared -->|"program として読む"| verify
  shared -->|"n 番目の命令として読む"| table
  real --> kernel["Linux"]
  linux_model -.->|"記録と照合して確かめる"| kernel
```

| 部品 | 責務 | 置き場所 |
| --- | --- | --- |
| `programs.lyr` | 命令の型と、create、子、start のプログラム | `proof/linux/runtime/programs.lyr` |
| コマンド | 引数を読み、`create` か `start` を始める | `runtime/lyrun.lyr` |
| `request` | `config.json` を読み、対応しない設定を拒否する | `runtime/config.lyr` |
| `verify` と Runtime Model | 事実、許可、プロセスの合成、安全の定義 | `proof/linux/runtime/` |
| Linux Model | Linux のオブジェクト、権限、syscall | `proof/linux/` |
| `perform` | 命令を順に `act` で起こす。失敗したら後始末の命令に移る | `runtime/perform.lyr` |
| 判定 | 観測した値から、危険な操作をしてよいかを決める。証明と実行の両方が読む | `proof/linux/runtime/decisions/` |
| 関門 | 観測して判定を呼ぶ。真のときだけ、その操作を行える値を返す | `runtime/child/name.lyr` |
| Handler | 命令を、下の部品の呼び出しに変える | `runtime/creator.lyr`、`child.lyr`、`starter.lyr` |
| 子だけの操作 | 名前、ユーザー、`execve` | `runtime/child/` |
| Linux の部品 | C の関数を包む。通信、Namespace、プロセス、ファイルの持ち主、失敗の理由に分ける | `runtime/linux/` |
| 管理ディレクトリ | 置き場所、FIFO、起動の許可 | `runtime/home.lyr` |
| 対応表 | `uid_map` と `gid_map` を書く | `runtime/maps.lyr` |
| 試験用の Handler | 命令を記録し、指定した命令を失敗させる | `runtime/tests/` |

## プログラムと命令

1 つのプログラムは、「命令、失敗したときに行う命令、残りのプログラム」の並びである。
命令は引数を持たない。ホスト名などの値は `request` から Handler に渡す。

```lyren
let {pub} create_steps : (instruction -> instruction -> p -> p) -> p -> p :=
  | do done ->
    do spawn give_up (
      do write_maps kill_child (do hear_ready kill_child (do publish kill_child done))
    )
```

`p` は結果の型を表す文字である。証明側は `p` に `program` を入れ、実行側は「n 番目の命令」を入れる。
実行側は、命令を 1 つ進めるたびにプログラムを読み直す。長さの上限は無い。
証明側は、このファイルから `program` を作って検証する。別に書いた写しは無い。

選択は共有ファイルの外で行う。`hostname` があれば `check_name` と `set_name` を足す関数を、なければ何もしない関数を、子のプログラムに渡す。

### 検査の考え方

eBPF Verifier と同じように、プログラムを動かす前に、命令の前提がそろうことを確かめる。
前提は 2 種類に分けて扱う。

| 種類 | 例 | 性質 |
| --- | --- | --- |
| 事実 | 子が隔離された、対応表が書かれた | 一度成り立てば失われない。誰についての事実かは、役割で添字付ける |
| 許可 | コンテナのプログラムを始めてよい | 同時に 1 か所にしか無い。使うと消える |

- `verify` は、各命令に必要な事実が、それより前の命令でそろうことを調べる。
- 許可を使う命令は、許可を持っているプロセスにだけ認める。
- 失敗したときの命令は、許可に触れてはならない。

### プロセスの流れ

```mermaid
sequenceDiagram
  participant C as create
  participant K as 子
  participant S as start
  C->>K: spawn（1 回の clone で User、UTS などを作る）
  C->>K: write_maps
  K->>K: hear_mapped（自分の対応表を読んで判定する）
  K->>K: check_name（自分の Namespace を見て判定する）
  K->>K: set_name
  K->>K: switch_root（コンテナの rootfs に切り替える）
  K->>C: say_ready
  C->>C: publish（起動の許可を棚に置く）
  Note over C: create は終わる
  S->>S: claim_permit（棚から許可を取る。1 人だけ成功する）
  S->>K: send_permit（FIFO）
  K->>K: take_permit、lock_down、run
  K-->>S: hear_run（FIFO が閉じれば成功、エラー番号が届けば失敗）
  Note over S: start は終わる
```

- 棚は、管理ディレクトリの中のファイルで表す。`rename` で取るので、2 つの start が同時に来ても片方しか成功しない。
- 許可を取った start が死ぬと、そのコンテナは起動できない。二重に起動するより安全な側を選んだ。利用者は `delete` してから作り直す。
- start は、最後の命令 `hear_run` で、`execve` の結果を待つ。次の節に書いた。

### start が実行の成功を確かめる方法

子は、結果を知らせる FIFO `outcome` を、`O_CLOEXEC` を付けて開いている。`execve` が成功すると、この fd は閉じる。

1. 子は、`execve` の直前に 1 バイトを書く。
2. `execve` が失敗したら、エラー番号をもう 1 バイト書く。
3. start は、FIFO が閉じるまで読む。

| start が読んだもの | 意味 | 報告 |
| --- | --- | --- |
| 何も届かずに閉じた | 子が `execve` の前に死んだ | 失敗 |
| 1 バイトで閉じた | `execve` に成功した | 成功 |
| 2 バイト届いた | `execve` に失敗した | 理由を出して失敗 |

区別できない場合が 1 つ残る。子が 1 バイト目と `execve` の間で強制終了されると、すぐに終わったプログラムと同じに見え、成功と報告する。

ほかに、次のことを決めた。

- start は、待つ時間に上限を設けない。止まった子をいつまで待つかは、呼んだ側が決める。
- start が待つ間に死んでも、許可は `claimed` という名前で残る。次の start は許可を取れず、二重には起動しない。
- 「実行に成功した」は、Runtime Model の事実にしない。テストで確かめる。

### 管理ディレクトリ

コンテナごとに `/run/lyrun/ID/` を作る。`--root` を渡すと、`/run/lyrun` の代わりにそのフォルダを使う。

| 名前 | 役割 |
| --- | --- |
| `go` | 許可を送る FIFO |
| `outcome` | 実行の結果を知らせる FIFO |
| `permit` | 起動の許可を置く棚 |
| `claimed` | 取られた許可。start が `permit` の名前を変えて作る |
| `process` | 子の pid、開始時刻、bundle のパス |
| `cgroup` | `create` が作った cgroup のパス。前からある cgroup を使うときは、このファイルを作らない |

`create` は、`/run/lyrun` を `0700` で作る。前からあるときは、所有者が自分で、ほかのユーザーが書き込めないことを確かめる。
Linux Model にファイルの権限が無いので、この検査は検証済みではない。テストで確かめている。

## 実行側の構造

- `spawn` の Handler は `clone` を 1 回だけ呼ぶ。子はその場で、自分のプログラムと自分の Handler に移る。
- 子の Handler は `spawn` を扱わない。
- 子は、プログラムが終わると `exit_group` で終わる。作成側の続きに戻ることはない。
- 命令をまたいで使う fd は、数として持つ。Handler は線形の値を状態に持てないためだ。
- 1 つの命令の中で開いて閉じる fd は、線形型で持つ。閉じ忘れと二重の close が型エラーになる。
- 文字列をカーネルに渡すメモリは `calloc` で取り、番地を `u64` で扱う。これを行うのは `runtime/linux/memory.lyr` だけである。
- 失敗は、型 `trouble` の値を `fail` で運ぶ。Handler が `attempt` で受け、`act` の答えに変える。
- 通信の読む端と書く端は、別の型 `ear` と `mouth` で表す。取り違えるとビルドが落ちる。
- ファイルの読み書きは、標準の `env.std.fs` で行う。権限を指定するディレクトリの作成、所有者の確認、FIFO は C の関数を使う。標準に無いためだ。

## 証明すること

次の定理を証明した。create と子が 1 つずつ、start がいくつあってもよい。
lyrun の 3 本のプログラムだけでなく、`verify` を通るすべてのプログラムについて成り立つ。
プロセスの進む順番、途中の失敗、強制終了、ほかのプロセスの動きは問わない。

| 定理 | 内容 |
| --- | --- |
| 名前 | `set_name` を行う Task は、起動前に無かった User Namespace の下にいる。その書き込みは、起動前からあった Namespace を、どの種類でも変えない |
| 判定済みの名前 | 子がどう作られたかによらず、`set_name` を行う Task は判定済みである。その書き込みは、作成側と、その祖先が所有する UTS を変えない |
| 起動は 1 回 | コンテナのプログラムは、高々 1 回しか始まらない |
| 空でない | 起動直後を表す状態 `booted` から、`run` まで到達する実行がある |

最終の定理は `linux/on_linux.lyr` に 2 つある。互いに、もう一方が頼るものを使わない。

| 定理 | 頼るもの | 頼らないもの | 守る範囲 |
| --- | --- | --- | --- |
| `safe_on_linux` | `clone` が正しいフラグで成功したこと | 判定の答え | 起動前からあった Namespace のすべて |
| `checked_on_linux` | 判定が真であること | `clone` のフラグと、子が生まれた経緯 | 作成側と、その祖先が所有する UTS |

`checked_on_linux` は、ほかのコンテナの UTS を守るとは言わない。判定は、その Namespace が新しいかどうかを見ていないためだ。
そこは `safe_on_linux` が言う。

到達する例は `linux/example_run.lyr` の `a_container_reaches_its_program` にある。

### 定理の内部の仮定と、信頼境界

「仮定」と呼ぶものは 2 種類ある。混ぜると、証明で減らせるものと減らせないものの区別が付かなくなる。

| | 定理の内部の仮定 | 実装全体の信頼境界 |
| --- | --- | --- |
| 何か | 定理の前提と、モデルの定義に書き込んだこと | 定理には現れず、定理を実際の lyrun に当てはめるときに要ること |
| どこで分かるか | `proof/linux/` のコード | この文書だけ |
| 崩れると | 定理が、その実行について何も言わない | 定理は正しいまま、lyrun が定理のとおりに動かない |
| 減らし方 | 証明に置き換える | 実行時検査、テスト、実機との照合。無くすことはできない |

**定理の内部の仮定**

| 仮定 | コードの場所 | 扱い |
| --- | --- | --- |
| 起動前の Linux の状態が `well_formed` である | `safe_on_linux`、`checked_on_linux`、`lyrun_is_safe`、`ready_at_execve` の前提 | 残す |
| 番号の比較と、capability の集合の比較が正しい | `ready_at_execve` の前提 `reads_numbers` と `compares_sets` | 残す。実行側は文字列とビットで比べるためだ |
| 起動前に、作成側の User Namespace がある | `checked_on_linux` と `lyrun_is_safe` の前提 | 残す。create が fd を開いておくことで満たす |
| 読んだ番号が同じことと、同じ User Namespace であることが一致する | `checked_on_linux` と `lyrun_is_safe` の前提 `tells_apart` | 残す。比べる間は fd を開いておく |
| lyrun のプロセスは、仕事が残っている間、命令の列にある syscall だけを呼ぶ | `linux/calls.lyr` の `calls_of` | 残す。列が実装と合うことは、段階 4 で照合する |
| 外のプロセスは、メッセージを作らず、起動の許可も動かさない | `together.lyr` の `drifts` | 残す。管理ディレクトリの保護で満たす |
| 起動の許可は 1 つだけで、初めは create が持つ | `begins.lyr` の `at_first` | 残す。管理ディレクトリを新しく作ることで満たす |
| プロセスと Task の対応は、`clone` が成功したときに決まり、その後は変わらない | `tasks.lyr` の `keeps_tasks` | 残す。pid の取り違えを防ぐことで満たす |
| lyrun の 2 つのプロセスが、同じ Task であることはない | `tasks.lyr` の `machine` の `apart` | 残す。`clone` は新しい Task を作り、create と start は別に起動されることで満たす |

**実装全体の信頼境界**

| 信頼するもの | 減らす手段 |
| --- | --- |
| Linux Model が、実際の Linux と合っている | 記録との照合。`clone` と `sethostname` は段階 1、残りは段階 4 |
| Handler が、命令のとおりの syscall を発行する | 記録との照合と、失敗の注入 |
| `perform` が、プログラムのとおりに動く | 記録の Handler による試験 |
| `programs.lyr` を full 方言に直す 1 行の書き換えが、意味を変えない | 記録の Handler による試験 |
| `request` が、`config.json` を正しく表す | 設定の組み合わせの試験。名前の有無だけは、段階 3 で証明する |
| 管理ディレクトリを、root 以外が書けない | 実行時検査 |
| `runtime/child/name.lyr` が、正しいファイルから値を読む | 作り方を変えた子と、作成側が下にいる場合の試験 |
| `NS_GET_PARENT` の `EPERM` が、親が見える範囲に無いことを意味する | 実際の Linux での試験 |
| 実行側の `same`、`both`、`not` が、等しさ、かつ、否定である | 読んで確かめる。判定の試験でも使う |
| Lyren の検査器とコンパイラ、libc、カーネル、ホストの root | なし |

判定を共有したことで、信頼の仮定は次のように変わった。

| | 仮定 |
| --- | --- |
| 不要になった | 作成側の名前を守るために、Handler が `clone` に正しいフラグを渡すこと |
| 不要になった | 作成側の名前を守るために、`config.json` の解釈と、プログラムの選択が正しいこと |
| 新しく要る | 上の表の、`runtime/child/name.lyr` が読むファイル、`NS_GET_PARENT` の意味、`same`、`both`、`not` の 3 つ |
| 新しく要る | 読んだ番号についての `tells_apart` |
| 新しく要る | 判定の外で C の関数を束縛しないこと |

新しい仮定が崩れると、`checked_on_linux` だけが当てはまらなくなる。`safe_on_linux` には影響しない。
どちらの定理も、命令を単位とする実行についてのものである。syscall 1 回ずつの実行については、次の節の `lyrun_is_safe` が 2 つをまとめて言う。

段階 2 は内部の仮定を減らす。その代わり、Linux Model に足した操作の分だけ、実際の Linux との一致を信頼する範囲が広がる。
足した操作は、段階 4 で照合する。

### 命令の意味は syscall の列である

以前は、`spawn`、`check_name`、`set_name` 以外の 16 個の命令に「実行後の状態は、何かの syscall を 0 回以上行って届く状態である」とだけ仮定していた。今は、命令ごとに呼ぶ syscall の列を `runtime/linux/calls.lyr` に書き、この仮定を証明に置き換えた。

| 命令 | Linux Model にある syscall を、呼ぶ順に並べたもの |
| --- | --- |
| `write_maps` | `close` 2 回、`cgroup.procs` を開いて閉じる、`uid_map` を書く、`gid_map` を開いて閉じる |
| `hear_ready` | `/proc/PID/stat` と、子の記録のファイルを、1 つずつ開いて閉じる |
| `publish` | 許可のファイルを開いて閉じる |
| `hear_born` | `close` 2 回 |
| `hear_mapped` | `/proc/self/uid_map` と `/proc/self/gid_map` を、1 つずつ開いて閉じる |
| `check_name` | `/proc/self/ns` のファイルを 2 つ開く。UTS の所有者を開く |
| `lock_down` | 設定に無い capability を bounding から外す `prctl`、`setresuid`、`capset`、`no_new_privs` を付ける `prctl` |
| `run` | 3 番以降の fd に印を付ける `close_on_exec_from`、`execve` |
| `find_child` | FIFO を 2 つ開く |
| そのほか | 無し。1 バイトの読み書きや `rename` は、モデルの状態を変えない |

列の中身は、`strace` で見た実際の呼び出しに合わせた。自動で照合するのは段階 4 である。

`runtime/call_by_call.lyr` が、この列を 1 回ずつ進む実行を定義する。1 歩は次のどれかである。

| 1 歩 | 意味 |
| --- | --- |
| 次の呼び出し | 列の次の syscall に成功する。`close` のように失敗を無視するものは、失敗しても進む |
| 命令の完了 | 列を呼び終え、次の命令に移る |
| 命令の失敗 | 次の syscall が失敗したか、モデルに無い理由で止まった。それまでの効果は残る |
| 死 | Task が終わる。列の途中でもよい |
| 外の Task | 仕事の残った lyrun のプロセスではない Task が、syscall を 1 回呼ぶ。どの syscall でもよい |

lyrun の別のプロセスも、命令の途中に割り込む。割り込むときも、自分の列のとおりにしか呼ばない。

`runtime/proofs/calls_are_a_run.lyr` は、この実行が必ず、命令を単位とする実行にもなることを証明する。そのため、既存の定理は弱めずに使える。

結論は `runtime/linux/on_linux_call_by_call.lyr` の `lyrun_is_safe` である。命令の途中を含む、どの時点でも次が成り立つ。

- 名前を書く直前のプロセスは、判定を通っている
- その書き込みは、起動前からあった Namespace と、作成側から上の UTS の名前を変えない
- `run` に着いたプロセスは、最初に着いたプロセスである

`execve` を呼ぶときの状態は、同じ実行についての別の定理 `ready_at_execve` が言う。「コンテナのプログラムが始まるときの状態」の節に書いた。

途中で失敗したときに残るものの例を示す。

| 命令 | 残るもの |
| --- | --- |
| `write_maps` | `gid_map` で失敗しても、uid の対応表は書かれたままである。2 度は書けないので、やり直せない |
| `lock_down` | uid だけが変わり、`no_new_privs` が付いていない Task |
| `find_child` | 1 つ目の fd |

この形にも、まだ言っていないことがある。

- `close` が閉じる fd は、どの番号でもよいことにしている。正しい fd を閉じるとは言わない。
- `check_name` は、最後の `ioctl` で「下にある」と分かると fd が 1 つ増える。その後は必ず失敗するので、列に入れていない。
- 列が最後まで成功しうることは、命令ごとの例で確かめた。起動の全体を通した例は、命令を単位とする実行にしか無い。

### `run` の直前と、`execve` の後

2 つの権限は違うものである。`execve` は Credential を計算し直すためだ。

| | `run` の直前 | `execve` の後 |
| --- | --- | --- |
| どうやって知るか | 子が読む | 読めない。もうコンテナのプログラムが動いている |
| 何に使うか | 判定の入力 | 定理の結論 |
| 増えることがあるか | | root が実行したとき、setuid のファイル、capability の付いたファイルで増える |

減ることもある。root でない Task は、普通のプログラムを `execve` すると capability を失う。そのため、片方の値をもう片方の代わりに使わない。

判定は、上限 `limit` と、`run` の直前の Credential から決める。

> `may_run limit` が真である ⇔ `no_new_privs` が付いていて、permitted が `limit` に収まっている

次のことを、`theorems/execve.lyr` の `a_program_stays_in_the_limit` で証明した。

> 判定が真だった Task が `execve` に成功したら、その直後の permitted と effective は `limit` に収まっている

根拠は [`cap_bprm_creds_from_file`](https://github.com/torvalds/linux/blob/v6.12/security/commoncap.c) にある。`no_new_privs` が付いていて permitted が増えるときは、元の permitted との共通部分に切り詰める。
その後で ambient を足すが、ambient は元の permitted に含まれる。含まれないときは、`execve` が `EPERM` で失敗する。

判定と実行側の部品は次のとおりである。

| 部品 | 場所 |
| --- | --- |
| 判定 `may_run` | `runtime/decisions/run.lyr` |
| 判定が真のときのプログラムの権限 `a_yes_limits_the_program` | `runtime/decisions/limited_run.lyr` |
| 観測 `privileges`。`prctl` と `capget` で読む | `runtime/child/user.lyr` |
| 判定してから `execve` を呼ぶ関数 | `runtime/child/program.lyr` |

- **判定と `execve` の間**: ほかの Task が何を呼んでも、その Task の権限は変わらない。`proofs/calls/other_tasks.lyr` の `others_leave_it` で証明した。2 回に分けて読む間も同じである。
- **自分で変えないこと**: 判定と `execve` の間に、lyrun 自身は権限を変える syscall を呼ばない。これは証明ではなく、`runtime/child/program.lyr` の 1 つの関数を読んで確かめる。
- **省略できないこと**: C の `execve` を束縛しているのは、判定をする関数だけである。権限は一度成り立てば続く性質ではないので、`set_name` と違い、判定の結果を値として渡さない。
- **信頼すること**: `prctl` と `capget` が、今の権限を返すこと。ビットの比較が、capability の集合の比較と同じであること。
- **実行全体の定理との関係**: `ready_at_execve` の `limited` が、この判定の結果を使う。
- **言わないこと**: プログラムが後で新しい User Namespace を作ると、その中ではすべての capability を持つ。上限は、`execve` した User Namespace の中だけの話である。

`limit` は、root なら `config.json` の capability、そうでなければ空とする。

`config.json` の `/process/capabilities` は、次の形だけを受け付ける。ほかの形は、理由を付けて断る。

- `bounding`、`effective`、`permitted` が同じ集合である
- `inheritable` と `ambient` が空である
- 名前が Linux 6.12 にある

`capabilities` が無い設定では、どの集合も空にする。書き忘れた設定で、root がすべての capability を持つのを防ぐためだ。

`lock_down` は、`setresuid` の直後に `capset` を呼び、permitted と effective を `limit` に、inheritable を空にする。inheritable を空にすると、Linux が ambient も空にする。
`setresuid` だけでは足りない。create が root で、その root がコンテナの中の uid 5 になる設定では、子は初めから uid 5 である。uid が変わらないので、Linux は capability を消さない。
`limit` を超えるものが残らないことは、`runtime/linux/no_power.lyr` で証明した。

bounding からは、`config.json` に無い capability を外す。外すには `CAP_SETPCAP` が要るので、`setresuid` より前に行う。
上限を守るためには、bounding を外さなくてもよい。`no_new_privs` が付いた Task は、`execve` で permitted を増やせないためである。外すのは、設定のとおりにするためだ。

### 余分な fd を渡さない

コンテナのプログラムには、0 番から 2 番の fd だけを渡す。lyrun を呼んだ側が開いていた fd と、lyrun 自身の fd は渡さない。

| 何を | どこで |
| --- | --- |
| 3 番以降に close-on-exec を付ける `close_at_execve` | `runtime/child/open_files.lyr`。`execve` を呼ぶ関数の中にある |
| 判定 `may_be_open` | `runtime/decisions/run.lyr` |
| 判定が真のときに、`execve` の後の表が 0 番から 2 番だけになること `a_program_gets_three` | `runtime/decisions/open_files.lyr` |
| `execve` の直前に読み直す `only_three` | `runtime/child/open_files.lyr`。同じ関数の中で、印を付けた後に呼ぶ |

- **閉じずに印を付ける理由**: 子は、`execve` の失敗を FIFO `outcome` で知らせる。そのため、`execve` までは自分の fd が要る。
- **モデルの操作**: 印を付ける操作は `close_on_exec_from` で、Linux の `close_range` に `CLOSE_RANGE_UNSHARE` と `CLOSE_RANGE_CLOEXEC` を渡したものに当たる。自分だけの新しい表を作り、そこに印を付ける。
- **実際の操作**: `unshare(CLONE_FILES)` を呼んでから `/proc/self/fd` をたどり、fd ごとに `fcntl` を呼ぶ。`close_range` が Rosetta に無く、手元で試せないためだ。
- **印を付ける場所**: `run` の最初で、`execve` の 1 つ前である。Lyren の標準ライブラリは close-on-exec を付けずにファイルを開くので、印の後に何かを開くと、その fd に印が付かないためだ。
- **信頼すること**: `/proc/self/fd` が、開いている fd をすべて示すこと。また、印を付ける間と読み直す間に開くファイルを、`execve` の前に閉じること。

印が `execve` まで残ることは、次の 3 つに分けて証明した。

| 言うこと | 場所 |
| --- | --- |
| 印を付ける操作が成功すると、表は子だけのものになり、3 番以降のすべてに印が付く | `proofs/calls/marks.lyr`、`runtime/linux/mark_gate.lyr` |
| ほかの Task が何を呼んでも、子だけの表は変わらず、共有もされない | `proofs/calls/another_leaves_them.lyr` |
| 印を付けてから `execve` を呼ぶまで、子はほかの syscall を呼ばない | `runtime/proofs/just_before.lyr` |

`runtime/linux/program_files.lyr` の `the_program_has_no_more` は、その `execve` が成功すると、プログラムの表に 3 番以降が無いことを言う。

### rootfs に切り替える

子は、命令 `switch_root` で rootfs に切り替わる。処理は `runtime/child/root.lyr` の `enter_root` にある。失敗は `create` の失敗になる。

`say_ready` は、切り替えが済んだという事実 `switched` を必要とする。切り替えの前に準備ができたと伝えるプログラムは、検査を通らない。`runtime/proofs/switches_first.lyr` の `verified_switches_first` が、検査を通る子のプログラムすべてについて、この順番を証明する。

証明が言うのは命令の順番だけである。切り替えが次のとおりに行われることは、テストで確かめている。

1. マウントの変更がホストに伝わらないようにし、rootfs を自分自身に `nodev` で bind mount する
2. ホストの `/dev` に移ってから、`pivot_root` で root を切り替える
3. 設定の `mounts` を、書かれた順にマウントする。`mounts` が無ければ `/proc` と `/dev` だけをマウントする
4. `/dev` に `null`、`zero`、`full`、`random`、`urandom`、`tty` を bind し、`fd`、`stdin`、`stdout`、`stderr`、`ptmx` の symlink を置く
5. `maskedPaths` を隠す。ファイルには `/dev/null` を、フォルダには空の `tmpfs` をかぶせる
6. `readonlyPaths` を読み取り専用にする
7. 古い root を外す

- **`/proc` と `/dev` を切り替えの後に作る理由**: rootfs の中の `/proc` が symlink だと、切り替えの前ではホストのパスに行き着く。切り替えの後なら、行き着く先は rootfs の中である。
- **ホストの `null` で隠す理由**: コンテナの `/dev/null` は、rootfs の作り方しだいで別のものを指しうる。
- **`/sys` が拒否される場合**: ホストの `/sys` の一部が隠れていると、Linux は User Namespace の中の新しい `/sys` を拒否する。そのとき `create` は失敗する。
- **`setfsuid` を呼ぶ理由**: Linux は、コンテナに無いユーザーが `/dev` にファイルを作ることを断る。Linux Model は、ファイル用のユーザーが実効ユーザーと同じだと仮定している。`lock_down` までの間は、この仮定が成り立たない。その間に、子はファイルを開かない。
- **まだモデルに無いこと**: マウント、root、cwd。ここで呼ぶ syscall は、`runtime/linux/calls.lyr` の列にも無い。

### コンテナのプログラムが始まるときの状態

`execve` を呼ぶときに成り立つべきことを、`runtime/linux/container_ready.lyr` の `container_ready` に 1 つにまとめた。rootfs などの保証は、ここに項目を足していく。

| 項目 | 言うこと |
| --- | --- |
| `isolated` | 子は、起動前には無かった User Namespace の下にいる。設定で分けた種類の Namespace は、どれもその下にある User Namespace が所有する |
| `limited` | `no_new_privs` が付いていて、permitted が上限に収まっている |
| `user` | 実 uid、実効 uid、保存 uid が、設定の対応表で `uid` が指すユーザーである |
| `files` | 3 番以降の fd のすべてに close-on-exec が付いている |

`runtime/linux/ready_at_execve.lyr` の `ready_at_execve` が、次のことを言う。対象は `lyrun_is_safe` と同じ実行 `lyrun_runs` である。

> lyrun のどの実行でも、生きている Task がコンテナのために `execve` を呼ぶとき、その Task は `container_ready` を満たしている

- **いつの話か**: `run` に着いた時ではなく、`execve` を呼ぶ時である。最後の判定は、その 2 つの間にあるためだ。
- **`execve` に限る理由**: `run` は、`execve` の前に fd の印を付ける。その呼び出しの時点では、`files` はまだ成り立たない。
- **生きている Task に限る理由**: モデルは、終わった Task の呼び出しも `ESRCH` の失敗として 1 手に数える。その Task には、言うべき状態が無い。
- **分ける種類**: `isolated` は、設定が分けるとした種類についてだけ言う。分けなかった種類は、ホストと共有している。
- **root の `limited`**: 上限は `config.json` の capability である。モデルにある 5 つの capability について言う。ほかの capability は、実際の Linux で動かすテストだけで確かめている。
- **setuid のファイル**: `user` は `execve` の直前までの話である。ただし、`no_new_privs` が付いていれば、`execve` が setuid のファイルを実行してもユーザーは変わらない。`theorems/execve_user.lyr` で証明した。
- **空の約束ではないこと**: `runtime/linux/example_ready.lyr` に、起動したホストから実際の syscall で `container_ready` まで届く例がある。その `execve` が成功することは `example_execve.lyr` にある。

`proof/linux/check.sh` は、項目ごとに定義を 1 か所壊し、証明が落ちることを確かめる。

#### 崩れ方で確かめ方を変える

`container_ready` に足す条件は、誰が崩せるかで 3 つに分ける。

| 崩れ方 | 例 | 確かめ方 |
| --- | --- | --- |
| 一度成り立てば続く | Namespace の隔離、uid の対応表 | いつ確かめてもよい。続くことを証明する |
| 自分だけが崩せる | capability、`no_new_privs`、uid、共有していない fd の表 | 確かめた後に、自分が崩す syscall を呼ばないことを証明する |
| 他人も崩せる | rootfs、Mount の一部 | 直前に確かめるだけでは足りない。先に、他人が崩せない状態を作る |

段階 3 で条件を足すときは、先にこの表のどれに当たるかを決める。

### 言わないこと

- ホストのファイルとプロセスが見えないことは、証明していない。rootfs に切り替わることは、テストだけで確かめている。
- 起動がいつか終わることは言わない。
- start が成功と報告したとき、コンテナのプログラムが始まっていることは、定理としては言わない。テストで確かめる。
- カーネルのバグ、サイドチャネル、資源の使い切りは扱わない。

## 何で確かめるか

| 対象 | 証明 | 実行時検査 | テスト | 信頼 |
| --- | --- | --- | --- | --- |
| 命令の順番、許可、後始末 | ○ | | | |
| `execve` に成功したかの報告 | | ○ `hear_run` で結果を待つ | ○ 失敗と、直前の強制終了を試す | |
| `clone`、`sethostname` の効果 | ○ | | 記録と照合（段階 1 から） | |
| ファイル、`uid_map`、`execve` の効果 | ○ Linux Model に足し、命令ごとの列に入れた | | 記録と照合 | |
| 対応表が求めたとおりか | ○ 判定が真なら、その後も uid は設定のユーザーを指す | ○ 子が読み、`is_the_line` で判定する | ○ 違う対応表と、書かれていない対応表を試す | 読み方を信頼する。gid の証明は無い |
| UTS を所有する User Namespace | ○ 判定が真なら安全である | ○ `may_rename` で判定する | ○ 誤った子の作り方を試す | 読み方を信頼する |
| `execve` の後の capability | ○ 判定が真なら上限を超えない | ○ `execve` の直前に `may_run` で判定する | ○ 権限が多い子と、`no_new_privs` の無い子を試す | 読み方を信頼する |
| 残った fd | ○ `execve` を呼ぶとき、3 番以降のすべてに印が付いている | ○ `execve` の直前に `may_be_open` で判定する | ○ 余分な fd を開いたまま lyrun を呼ぶ | 読み方を信頼する |
| 管理ディレクトリを他人が書けないこと | | ○ 所有者と権限を調べる | | root は信頼する |
| `request` がプログラムに正しく反映されること | 段階 3 で足す | | ○ | |
| `perform`、Handler | | | ○ 全命令の失敗を試す | ○ |
| Linux Model と実際の Linux の一致 | | | ○ | ○ |
| Lyren の検査器とコンパイラ、カーネル | | | | ○ |

実行時検査が成功すると、命令が事実を与える。その事実を後の命令の前提にすると、検査を飛ばしたプログラムは `verify` を通らない。

### 対応表の判定

子は `hear_mapped` で、対応表を書いたという知らせを待つ。そのあと自分の対応表を読み、設定と同じかを判定する。新しい命令にしなかったのは、「対応表が書かれた」という事実を、この命令がもう与えているためである。
`lock_down` は、その事実を前提にする。

> `is_the_line` が真である ⇔ 読んだ行の 3 つの番号が、設定の番号と同じである

`runtime/decisions/asked_users.lyr` の `a_yes_lasts` で、次のことを証明した。

> 判定が真なら、その後に誰が何を呼んでも、その User Namespace の uid は、設定がその番号で指したユーザーを指す

`setresuid` は、この対応で番号をユーザーに直す。

- **省略できないこと**: 実行側の `become` は、判定が真のときにしか作れない値 `right_users` を受け取る。`set_name` と同じ方法である。
- **信頼すること**: `/proc/self/uid_map` が、今ある対応表を、親の User Namespace から見た番号で示すこと。2 つの文字列が同じなら、同じ番号であること。
- **gid**: 実行側は `gid_map` も同じ関数で判定する。Linux Model に Group が無いので、意味は証明していない。
- **実行全体の定理との関係**: `ready_at_execve` の `user` が、この判定の結果を使う。

## `state`、`kill`、`delete`

`runtime/commands.lyr` にある。起動のプログラムの外にあり、証明の対象ではない。テストで確かめている。

`create` は、子の pid、開始時刻、bundle のパスを `/run/lyrun/ID/process` に書く。状態は、そのつど Linux に聞いて決める。

| 状態 | 決め方 |
| --- | --- |
| `creating` | フォルダはあるが、子の記録がまだ無い |
| `created` | 子が生きていて、FIFO `go` を開いている。子は `execve` までこれを開いている |
| `running` | 子が生きていて、`go` を開いていない |
| `stopped` | 子が居ないか、終わって回収を待っている |

- **別のプロセスに signal を送らない**: pid は再利用される。先に pidfd を開き、その後で開始時刻が記録と同じことを確かめ、pidfd に送る。確かめた時に同じプロセスなら、pidfd を開いた時も同じプロセスだったからである。
- **`kill`**: signal を省くと `TERM` を送る。PID 1 で動くプログラムは、自分で受け取る設定をしていない signal を、`KILL` と `STOP` を除いて無視する。
- **`delete`**: 止まったコンテナだけを消す。`--force` を付けると、`KILL` を送り、終わるのを待ってから消す。コンテナが無くても成功する。
- **残るプロセス**: `delete` は、コンテナの cgroup に残ったプロセスも全部止める。ただし、前からある cgroup を使うときは止めない。ほかのコンテナのプロセスが居るかもしれないためである。

## cgroup

`runtime/resources.lyr` が設定を cgroup v2 のファイルの値に直し、`runtime/cgroup.lyr` が書く。対象は v2 だけである。モデルには無く、テストで確かめている。

1. `create` は、子を作る前に cgroup を作り、上限を全部書く
2. `write_maps` の最初に、子を cgroup に入れる。子は対応表を待って止まっているので、上限の外では何もしない
3. 失敗したときと `delete` のときに、cgroup を消す

- **場所**: `cgroupsPath` は `/sys/fs/cgroup` から始まる。相対パスも同じに扱う。無ければ `/lyrun/ID` を使う。
- **前からある cgroup**: プロセスが居るか、止められていれば、エラーにする。空なら使うが、`delete` では消さない。
- **かけられない上限**: エラーにする。v2 に対応するものが無い項目も、カーネルが受け付けない値も同じである。
- **`cpu.shares`**: `runc` と同じ値に直す。2 の累乗では同じになり、その間は直線でつなぐ。
- **上位の cgroup**: 使えるコントローラを、全部まとめて下に渡す。一部だけを渡すと、下の cgroup にプロセスを入れられなくなることがあるためだ。
- **デバイスの規則**: 受け付けるが、Linux には渡さない。v2 で渡すには eBPF のプログラムが要る。代わりに、次の 3 つで、規則の対象になるデバイスに届かないようにしている。
  - User Namespace の中では、デバイスを作れない
  - rootfs を `nodev` でマウントするので、イメージに入っているデバイスは開けない
  - 置くデバイスは、`runc` が規則に関わらず許可するものだけである
- **cgroup の Namespace**: まだ作らない。設定にあれば断る。

## `containerd` からの呼ばれ方

`containerd` は、`runc` と同じ引数で lyrun を呼ぶ。引数は `runtime/arguments.lyr` が読む。

- **`--log`**: `create` と `start` などの失敗の理由を、JSON で 1 行書く。`containerd` はこれを読んで、利用者に理由を見せる。子は書かない。
- **`--log-format`**: 値を見ない。記録はいつも JSON である。
- **`--pid-file`**: 子の pid を書く。書けなければコンテナを消し、`create` は失敗する。

## 最初のリリースが対応する設定

今は、下の表の Namespace を作る。`root.path` が `/` なら、ホストのファイルをそのまま使う。

| 設定 | 扱い |
| --- | --- |
| `linux.namespaces` の `user` | 必須。新しく作るものだけ |
| `uts`、`network`、`mount`、`pid`、`ipc` | 新しく作るものだけ |
| 既存の Namespace への `path` | 拒否する |
| `hostname` | 省略できる。指定するなら `uts` も要る。OCI の仕様より厳しい、lyrun の制限である |
| `root.path` | 対応する。`/` 以外には、`mount` と `pid` の Namespace が要る。相対パスは bundle から始まる |
| `root.readonly` | 拒否する |
| `process.args`、`env`、`cwd` | 対応する。プログラムの名前に `/` が無ければ、`execvp` と同じように `env` の `PATH` から探す |
| `process.noNewPrivileges` | `true` を必須にする |
| `process.user.additionalGids` | 対応する。コンテナの中の番号で、対応表に無ければ `start` が失敗する |
| `process.rlimits` | 対応する。子の準備が終わった後に `create` がかける。ホストの権限が無いと、上限を上げられないためだ |
| `uidMappings`、`gidMappings` | 1 行だけ |
| `mounts` | `proc`、`tmpfs`、`devpts`、`mqueue`、`sysfs` に対応する。`mqueue` には `ipc`、`sysfs` には `network` の Namespace が要る。ホストのフォルダの bind は拒否する |
| `linux.maskedPaths`、`linux.readonlyPaths` | 対応する。無いパスは無視する |
| `linux.cgroupsPath`、`linux.resources` | cgroup v2 で対応する。下の「cgroup」を見る |
| seccomp、hooks | 拒否する |

OCI の仕様にある項目で対応しないものは、エラーにする。
仕様に無い未知の項目は、[仕様の定め](https://github.com/opencontainers/runtime-spec/blob/main/config.md#extensibility)に従って無視する。

## Lyren の機能とその使い方

`b79277ca` で証明とランタイムの検査が通る。下の表は `b0a9775e` で確かめた。「仕様」は文書に書かれていること、「動作」は手元で動かした結果を指す。

### 既存の機能で実現できること

| 機能 | 動作 | 使う場所 |
| --- | --- | --- |
| 依存型と帰納的な定義 | 動く | Linux Model、Runtime Model |
| ユーザーが定義する effect と Handler | ネイティブで動く | `act` と、役割ごとの Handler |
| 線形型 | ネイティブで動く。順番の誤り 3 通りが型エラーになった | 1 つの命令の中の fd |
| `config.json` の読み取り | 標準の JSON ライブラリが、lyrun 全体と一緒に動く。ただし、ポインタの演算を使わないことが条件である | `request` |
| C の関数の束縛 | 整数と、整数へのポインタなら動く | libc の `syscall`、`malloc` など |

### 組み合わせて実現できること

| 組み合わせ | 動作 |
| --- | --- |
| 1 つのソースを証明と実行で共有する | 動く。違いは、命令の型に付ける `: type 0` と、その import だけ |
| effect、Handler、FFI で起動の全体を動かす | 動く。1 回の `clone` から `execve` まで、自作の C なしで通った |
| Handler を替えて、同じプログラムを記録し、失敗させる | 動く |

### 今のコンパイラの制約

| 制約 | 設計での対応 |
| --- | --- |
| 証明側は、effect のある呼び出しを扱えない | 証明ではプログラムをデータとして扱う |
| 選択の書き方が、2 つの方言で違う | 選択を共有ファイルの外に出す |
| 共有したプログラムは、木のまま実行側に渡せない | 木を作らず、n 番目の命令を引く関数として読む |
| `comptime` の値を証明に使えない | `verify` は証明側でだけ行う |
| full 方言では、コンストラクタごとに添字が違う型が未対応 | 段階を型の添字で表すことはしない |
| x86-64 の Linux でだけ C の関数を呼べる | 対象を x86-64 に限る |
| スライスを C に渡せない | 番地を `u64` で扱う |
| `ptr.from_mut` などの呼び出しが 1 つでもあると、大きなプログラムのビルドが上限に当たる | C に書かせる場所も番地で扱う。読むときは、C のレコードとして値で受け取る |
| 証明の検査には、一度に読める量の上限がある | 証明を小さなファイルに分ける |

### 独自に実装するもの

- 命令の型、`verify`、Runtime Model。effect の型は、命令の順番や許可の使い切りを保証しない
- `perform`
- Handler と、メモリを扱う小さな関数

### 将来、言語の機能で置き換えられるもの

| 今の独自実装 | 置き換える機能 | issue |
| --- | --- | --- |
| 命令の型 1 行を書き換える処理 | 両方の方言での、型の公開の仕方の統一 | [#6](https://github.com/hayama17/lyrun/issues/6) |
| `calloc` と番地の扱い | C に渡せるスライス | [#10](https://github.com/hayama17/lyrun/issues/10) |
| `mkdir`、`lstat`、FIFO のための C の関数 | `env.std.fs` の拡張 | [#11](https://github.com/hayama17/lyrun/issues/11) |
| libc の `syscall` | syscall を直接呼ぶ機能 | [#8](https://github.com/hayama17/lyrun/issues/8) |
| 上限に収めるための、証明ファイルの分割 | 検査器の上限の緩和か、必要な宣言だけを読む機能 | [#2](https://github.com/hayama17/lyrun/issues/2) |

## 採らなかった案

| 案 | 採らなかった理由 |
| --- | --- |
| 線形型の関数を直接つないで、起動処理を書く | 順番は守れるが、Linux Model の証明とつながらない。Handler は線形の値を状態に持てない |
| 証明した定義から、コードを生成する | 共有したソースで足りる。生成器と生成物の管理が要らない |
| Lyren の Specialization で、証明を S0 に変換する | 仕様では、入口の入力と結果が数と真偽値に限られる。出力も S0 になる。実行は試していない |
| Linux Model を Handler として動かす | Handler は 1 つの答えを返す。Linux Model は、ほかのプロセスの割り込みを含む起こり得るすべてを表す |
| 命令ごとに別の effect を定義する | 証明に使えず、Handler の節が増えるだけになる |
| syscall を C で書く | C なしで動くことを確かめた。1 つの言語で済み、失敗の確認を型が求める。問題が出た syscall だけ C に戻せる |

## 未解決の課題

### 設計を確定できない理由

残っていない。設計の成立を左右する次の 4 点は、動かして確かめた。
動かした場所は、Mac 上の amd64 のコンテナである。

| 問い | 結果 |
| --- | --- |
| 証明と実行が、同じプログラムを読めるか | 読める |
| 証明が前提とする 1 回の `clone` を、実行側で行えるか | 行える |
| `clone` で生まれた子が、Handler の中で自分のプログラムに移れるか | 移れる |
| `config.json` を、Lyren だけでプログラムにつなげるか | つなげる |

ただし、次のことが起きたら設計を見直す。

| 起きること | 見直す所 | 分かる時期 |
| --- | --- | --- |
| Linux Model に操作を足すと、証明が検査器の上限を超え、分割しても収まらない | 証明する範囲。命令の意味を小さなモデルに分ける | 段階 2 |
| 足した操作のもとで、定理 `safe` が成り立たない | 起動の手順そのもの | 段階 2 |
| Lyren の変更で、1 つのソースを両方の方言で読めなくなる | 共有の方法。コード生成に戻す | Lyren を上げるとき |

### 実装しながら解決できる課題

設計の構造を変えずに解ける。[runtime-plan.md](runtime-plan.md) の各段階に割り当てた。

| 課題 | 構造を変えない理由 | 段階 |
| --- | --- | --- |
| `request` とプログラムの対応を証明していない | 選択は「名前の有無」の 1 つだけである | 3 |
| rootfs の切り替えが、独立した命令になっていない | 命令を足す形になる | 3 |
| Mount Namespace の中身が Linux Model に無い | Linux Model の拡張で、Runtime Model は変わらない | 6 |
