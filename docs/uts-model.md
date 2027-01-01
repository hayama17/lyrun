# UTS namespace の形式モデル

lyrun がホストの名前に一度も書き込まず、指定された名前を持つ独立した UTS namespace でプログラムを起動することを示す。

モデルと証明は [`proof/uts/`](../proof/uts/) にある。`runtime/` のコードとはまだつながっていない。

## 構成

| ファイル | 内容 |
| --- | --- |
| `uts.lyr` | 最初に読む小さな例。2 Task・2 UTS の成功経路について、5 つの定理がある |
| `model.lyr` | Linux の状態と操作、lyrun の起動手順、満たしたい性質 |
| `launch.lyr` | 任意の状態と失敗の仕方について、P1、P2、P3 を証明する |
| `demo.lyr` | 正しい起動と、誤った起動の例 |
| `check.sh` | 全部の検査と、1 行ずつ壊す試験 |

## モデル

### 状態

`linux_state` は 2 つの写像を持つ。Task が持つのは所属先の番号だけで、名前は namespace の側にある。

| 写像 | 意味 |
| --- | --- |
| `namespace_of` | Task がどの UTS namespace に属するか |
| `uts_namespaces` | その番号の namespace が持つホスト名。無ければ `missing` |

Task、namespace、ホスト名は、それぞれ `task_id`、`namespace_id`、`hostname` という別々の型にした。取り違えると型エラーになる。
どれも中身は番号（自然数）である。証明に要るのは、同じものか違うものかだけで、文字列の中身は関係しない。

### 操作

| 操作 | 成功したときの変化 | 記録する書き込み先 |
| --- | --- | --- |
| `unshare_uts` | 新しい番号に今の名前をコピーし、呼んだ Task をそこへ移す | 無し |
| `set_hostname` | 呼んだ Task の所属先の名前を変える。共有中でもできる | 所属先の番号 |
| `wait_start`、`execute` | 変わらない | 無し |

失敗した操作は状態を変えない。操作ごとに、成否、操作後の状態、書き込み先を `event` として残す。

### 起動手順

`launch` は次の順に操作する。どこかで失敗すると、そこで止まる。

`unshare` → `sethostname` → `wait_start` → `execute`

### 比べる 2 つの起動

- **A**: 分離してから名前を設定する。`launch` のとおりの起動である
- **B**: 共有中の名前を変え、元に戻してから、A と同じ手順を行う

## 機械検証できた命題

前提は 3 つある。`launch.lyr` の `setting` にまとめた。

- ホストと子は別の Task である
- ホストの namespace が存在する
- 新しい ID の namespace は、まだ存在しない

それ以外は任意である。ほかの Task が何個あっても、どこに属していてもよい。子が最初からホストと別の namespace に居てもよい。

| 命題 | 名前 |
| --- | --- |
| **補助不変条件**: 分離した子の所属先は、ホストの最初の所属先と違う | `child_leaves_host` |
| **P1**: 成功しても、4 か所のどこで失敗しても、ホストの namespace への書き込みは履歴に無い | `launch_never_writes_host` |
| ホストから見える名前は、どの時点でも変わらない | `launch_preserves_host_name` |
| **P2**: 実行が始まったなら、ホストと子は分かれていて、名前は要求どおりである | `launch_hands_off_correctly` |
| **P3**: すべての操作が成功すれば、必ず実行が始まる | `launch_can_hand_off` |
| ある namespace への `sethostname` は、別の namespace の Task から見えない | `separate_write` |
| **記録に漏れがない**: `sethostname` の書き込みが自分の namespace に記録されていなければ、その Task から見える名前は変わらない | `write_is_recorded` |

P1 と名前の保存は、すべての事象について述べている。そのため、履歴の途中まで見た場合も含む。
「ホスト」は子以外の任意の Task なので、見ているだけのほかの Task についても同じことが言える。

`uts.lyr` の 5 つの定理は、`launch.lyr` に同じ名前で、任意の状態について成り立つ形である。

`write_target_after_split` / `host_stays_put` / `host_preserved` / `child_receives_name` / `shared_write_visible`

### デモとテストの場合

どれも、元の名前、途中の名前、要求名が何であっても成り立つ。

| 場合 | 証明したこと | 名前 |
| --- | --- | --- |
| A と B | 最後の状態は等しい | `equal_final_states` |
| A と B | 最後の状態だけを見る検査は、どう作っても同じ答えを返す | `no_final_check_tells` |
| A | ホストへの書き込みは無い | `a_never_writes_host` |
| B | ホストに書き込んだ。それでも P2 は満たす | `b_writes_host`、`b_hands_off_correctly` |
| 同じ名前で上書き | 名前の変化としては見えないが、書き込みである | `same_value_is_not_seen`、`same_value_is_a_write` |
| 分離の失敗を無視 | ホストに書き込む | `ignored_failure_writes_host` |
| 分離の前に設定 | ホストに書き込む | `early_write_writes_host` |

## モデルを 1 行変えるとどの証明が落ちるか

`check.sh` が実際に 1 行ずつ変えて確かめる。

| 変更 | 落ちる証明 |
| --- | --- |
| 最初の操作を `sethostname` にする | `every_event` |
| 失敗しても続ける | `every_event` |
| 必ず失敗する | P3 |
| 書き込みを事象に残さない | `write_is_recorded` |
| 新しい ID が使用中でもよいことにする | `fresh_is_new`。補助不変条件が使う |

`every_event` は、起動が残しうる事象を列挙した定理である。P1 と名前の保存は、これを使って証明している。

「落ちる証明」は、最初に落ちるものを指す。後に続く証明も落ちることがある。
証明が落ちるだけでは、命題が偽とは限らない。分離前の書き込みと失敗の無視については、P1 を破る履歴も `demo.lyr` で証明した。

## 仮定した Linux の動作

次はモデルに書いた規則で、証明はしていない。

| 仮定 | 根拠 |
| --- | --- |
| `unshare` は新しい namespace を作り、名前をコピーする | [`clone_uts_ns`](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname.c)。実機でも確認 |
| `sethostname` は、呼んだ時点の所属先だけを変える | [`sethostname`](https://github.com/torvalds/linux/blob/v6.12/kernel/sys.c)。実機でも確認 |
| 失敗した操作は、2 つの写像を変えない | 実機で、上限による `unshare` の失敗と、権限不足と長さ超過による `sethostname` の失敗を確認。ほかの失敗は未確認 |
| 新しい ID は、存在する namespace の ID と重ならない | 未確認。Linux の inode 番号は、消えた namespace のものが再利用されうる。ホストの namespace は、ホストのプロセスが使い続けるので消えない、と考えている |
| 待機と `execve` は、2 つの写像を変えない | 未確認 |
| 起動中、ほかのプロセスは何もしない | 未確認 |

「実機」は、Linux 6.18.35 の x86-64 コンテナを Mac の Rosetta で動かした環境を指す。

`unshare` の失敗を無視する反例は、実機でも起きた。namespace の上限を 0 にして `unshare` を失敗させ、そのまま `sethostname` を呼ぶと、親の名前が `leaked` に変わった。

## 実装との対応が未確認の部分

- `runtime/` が、`model.lyr` の `launch` のとおりに動くこと。今の lyrun に `create` / `start` は無い。ホスト名は固定の `lyrun` で、要求された名前は受け取らない
- 実装が呼んだ syscall と、モデルの履歴が一致すること。P1 を実装について言うには、この対応が要る。`/proc/<pid>/ns/uts` の照合で分かるのは P2 だけである
- Lyren の証明の検査器が正しいこと。Lyren は開発途中で、検査器自体は証明されていない

## 調べて分かった、モデルの外の危険

次に範囲を広げるときに、必ず入れる必要がある。どれも実機で起きた。

1. **名前を変える方法は 2 つある。** `/proc/sys/kernel/hostname` への書き込みでも変わる。こちらは [`CAP_SYS_ADMIN` を見ない](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname_sysctl.c)。権限を捨てた root でも、ホストの名前を変えられた。書き込み先は、ファイルを開いた時点ではなく書く時点の所属先で決まる
2. **無害なプロセスが 2 つ組むと、脱出できる。** 片方はホストの namespace の fd だけを持ち、片方は権限だけを持つ。単独ではどちらも名前を変えられない。fd を渡すと、`setns` を経てホストの名前が変わった。起動後の閉じ込めは、プロセスごとではなくコンテナ全体の条件として書く必要がある
3. **分離しただけでは、ホストの名前を読める。** 名前はコピーされるためだ。P2 が名前の設定まで要求しているのは、この点でも正しい

2 から、`Auth(s)` は「今できる操作」ではなく、「コンテナのプロセスが操作を続けて着く、すべての状態でできる操作」として導く必要がある。

## 次に決めること

1. 次の題材を mount と fd にするか、先に UTS の中で `setns`、fd、sysctl、ほかのプロセスまで広げるか。**後者を勧める。** 上の 1 と 2 を表せ、2 つの写像に数個足すだけで `Auth(s)` を導ける
2. P1 を実装につなぐ方法。候補は、syscall の記録を取ってモデルの履歴と照合することである

## 参照

[uts_namespaces(7)](https://man7.org/linux/man-pages/man7/uts_namespaces.7.html)、[unshare(2)](https://man7.org/linux/man-pages/man2/unshare.2.html)、[sethostname(2)](https://man7.org/linux/man-pages/man2/sethostname.2.html)
