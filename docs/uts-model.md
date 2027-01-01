# UTS namespace の形式モデル

lyrun がホストの名前に一度も書き込まず、指定された名前を持つ独立した UTS namespace でプログラムを起動することを示す。

起動の後に、どの条件ならホストの名前を変えられ、どの条件なら変えられないかも、Linux の操作の規則から導く。

モデルと証明は [`proof/uts/`](../proof/uts/) にある。`runtime/` のコードとはまだつながっていない。

## 構成

| ファイル | 内容 |
| --- | --- |
| `linux.lyr` | Linux の状態と操作。Task、fd table、Credential、User Namespace、Namespace、ホスト名を含む |
| `power.lyr` | 隔離される理由 1。権限が無ければ、Namespace に入れない |
| `reach.lyr` | 隔離される理由 2。たどり着く手段が無ければ、Namespace に入れない |
| `rename.lyr` | ホスト名を変えるのに必要な条件と、変えられる経路 |
| `runs.lyr`、`isolation.lyr` | 何回、どの順で操作しても、ホスト名を変えられない条件 |
| `model.lyr`、`launch.lyr` | lyrun の起動手順と、P1、P2、P3 の証明 |
| `after_launch.lyr` | 起動した後に、隔離が保たれる条件と破れる条件 |
| `demo.lyr`、`cases.lyr` | 起動 A と B の比較と、条件ごとの具体例 |
| `outside.lyr`、`maps.lyr` | 証明で使う部品 |
| `uts.lyr` | 最初に読む小さな例。ほかのファイルとは独立している |

`check.sh` は、全部を検査し、モデルを 1 行ずつ壊す試験も行う。

## モデル

### 状態

`linux_state` の全体を次に示す。実線は写像で、左のものを渡すと右のものが決まる。

```mermaid
flowchart LR
    Task["Task<br/>task_id"]
    Table["fd table<br/>table_id"]
    File["open_file<br/>closed / namespace_file / user_file"]
    Cred["Credential<br/>user, within, sys_admin"]
    NS["UTS Namespace<br/>unused / owned_by"]
    UserNS["User Namespace<br/>absent / initial / nested"]
    Host["hostname"]
    Sysctl["sysctl に書けるか<br/>bool"]

    Task -->|namespace_of| NS
    Task -->|table_of| Table
    Table -->|"files (fd の番号ごと)"| File
    File -->|namespace_file| NS
    File -->|user_file| UserNS
    Task -->|credential_of| Cred
    Cred -->|within| UserNS
    NS -->|"namespaces (所有者)"| UserNS
    UserNS -->|"parent (親)"| UserNS
    NS -->|hostnames| Host
    Task -->|"may_open (相手の Task)"| Task
    Task -->|sysctl_writable| Sysctl
```

図から読み取れること:

- ホスト名を持つのは Namespace で、Task ではない。同じ Namespace に居る Task は、同じ名前を見る
- fd を持つのは fd table で、Task ではない。table を共有する Task の片方が開いた fd は、もう片方も使える
- Namespace へ着く道は 2 つある。`namespace_of` は今居る場所で、`files` は `setns` で移れる場所である
- 権限は、Credential の `within` から User Namespace の木をたどって決まる。Namespace の所有者が、その木と Namespace をつなぐ

権限の判定は、次の 3 つの規則だけで決まる。定義は `linux.lyr` の `capable` にある。

```mermaid
flowchart TD
    Q["Credential は User Namespace u に<br/>権限を持つか"]
    Q --> A["u に居て、CAP_SYS_ADMIN を持つ"]
    Q --> B["u の親に居て、u を作ったユーザーである"]
    Q --> C["u の親に権限を持つ"]
    C -->|親について同じことを問う| Q
```

Task、Namespace などの番号は、それぞれ別々の型にした。取り違えると型エラーになる。
ホスト名の中身も番号である。証明に要るのは、同じ名前か違う名前かだけである。

### 操作

| 操作 | 許される条件 | 変わるもの |
| --- | --- | --- |
| `split_namespace` | 自分の User Namespace に権限がある | 新しい Namespace に移る。名前はコピーされる |
| `split_user` | 無し | 新しい User Namespace に移り、その中の権限をすべて得る |
| `split_files` | 無し | fd table のコピーを持つ |
| `setns`、UTS の fd | 移る先の所有者と、自分の User Namespace の**両方**に権限がある | 所属先 |
| `setns`、User の fd | 移る先に権限があり、今居る所ではない | Credential |
| `open_namespace`、`open_user` | 相手の Task を覗ける（`may_open`） | 自分の fd table |
| `send_fd` | 無し | 相手の fd table |
| `drop_admin` | 無し | `CAP_SYS_ADMIN` を失う |
| `rename`（`sethostname`） | 今の所属先の所有者に権限がある | 所属先の名前 |
| `write_sysctl` | ユーザーが root で、sysctl に書ける。**権限は要らない** | 所属先の名前 |

起動手順では、操作ごとに、成否、操作後の状態、書き込み先を `event` として残す。失敗した操作は状態を変えない。

どの規則も「ホストの名前を変えてよいか」には触れていない。次の節の条件は、これらの規則から導いた定理である。

### 起動手順

`launch` は次の順に操作する。どこかで失敗すると、そこで止まる。

`unshare` → `sethostname` → `wait_start` → `execute`

### 比べる 2 つの起動

- **A**: 分離してから名前を設定する。`launch` のとおりの起動である
- **B**: 共有中の名前を変え、元に戻してから、A と同じ手順を行う

## 起動手順について証明したこと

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

## ホスト名を変えられる条件

### 必要な条件

`write_needs`: ある Namespace の名前を書けるなら、次の 2 つが必ず成り立つ。

1. 書く Task が、その Namespace に居る
2. その Namespace の所有者に権限がある。または、root で sysctl に書ける

したがって、外に居る Task は、まず中に入らなければならない。中に入る操作は `setns` だけで、これには**手段（fd）と権限の両方**が要る。

### 変えられない条件

次のどちらか片方があれば、グループの Task は、どの操作を何回どの順で行っても、その Namespace の名前を書けない。
どちらも、グループが最初はその Namespace の外に居ることを前提にする。

| 理由 | 前提 | 関係しないもの | ほかの Task | 名前 |
| --- | --- | --- | --- | --- |
| **権限が無い** | 所有者の User Namespace に、グループの誰も権限を持たない | ホストの fd をいくつ持っていてもよい | 何をしてもよい | `isolated_by_power` |
| **手段が無い** | ホストの fd が無く、ホストに居る Task を覗けない | 権限をすべて持っていてもよい | **何もしないことが要る** | `isolated_by_reach` |

「権限が無い」ほうが強い。ほかの Task が fd を渡してきても成り立つ。

### 変えられる条件

手段と権限（移る先と、自分の User Namespace の両方）がそろえば、必ず変えられる。手段は 4 通りある。

| 手段 | 名前 |
| --- | --- |
| ホストの fd を持っている | `descriptor_and_power` |
| ホストに居る Task を覗ける | `view_and_power` |
| ほかの Task が fd を送ってくる。送る側に権限は要らない | `gift_and_power` |
| fd table を共有する Task が開く | `sharing_and_power` |

変えられる条件と変えられない条件の間には、隙間がある。移る先には権限があっても、自分の User Namespace に権限が無ければ、`setns` は断られる（`creator_is_refused`）。このとき別の経路が残るかどうかは、一般には証明していない。

## 前の定理は、どの条件で成り立たなくなるか

P1、P2、P3 と名前の保存は、新しいモデルでも**そのまま成り立つ**。どれも起動手順の中だけについての定理だからである。
起動の後や、ほかの Task の操作まで考えると、次の条件が要る。

| 前の定理 | 破れる条件 | 名前 | 保たれる条件 |
| --- | --- | --- | --- |
| P1: ホストに書き込まない | 起動前に開いた fd と、ホストへの権限が残っている | `old_descriptor_leads_back` | 起動の後に `CAP_SYS_ADMIN` を捨てる（`launch_then_drop_isolates`） |
| 同上 | 起動の後に fd が送られてきて、権限も残っている | `sent_descriptor_leads_back` | 別の User Namespace で動かす（`launch_without_power_isolates`） |
| 補助不変条件: 子の所属先はホストと違う | 上の 2 つと同じ。`setns` で戻れる | 同上 | 手段が無く、ほかの Task が何もしない（`launch_without_reach_isolates`） |
| P2: 名前は要求どおりである | 実行が始まる前に、権限を持つほかの Task が子の Namespace に入って書き換える | `stranger_renames_child` | 起動中に、ほかの Task が操作しない |
| P3: 成功できる | 子が自分の User Namespace に権限を持たない | | 権限があれば、2 つの操作は許される（`launch_is_allowed`） |
| 書き込みが無ければ、見える名前は変わらない | 見ている Task 自身が `setns` で移る | `moving_changes_the_view` | Namespace ごとに見れば、いつも成り立つ（`unwritten_keeps_name`） |

`launch_then_drop_isolates` は、ホストの Namespace が最初の User Namespace に属することを前提にする。普通のホストはこれに当たる。

### 具体例

`cases.lyr` は、定理の前提を満たす状態が実際にあることを示す。

| 権限 | 手段 | 結果 | 名前 |
| --- | --- | --- | --- |
| ある | ホストの Task が見える | 変えられる | `view_and_capability` |
| ある | fd が残っている | 変えられる | `descriptor_and_capability` |
| 捨てた | fd が残っている | 変えられない | `descriptor_without_capability` |
| 別の User Namespace ですべて持つ | fd が残っている | 変えられない | `descriptor_in_user_namespace` |
| ある | 無い | ほかの Task が何もしなければ、変えられない | `capability_without_reach` |
| 捨てた | 分離していない root | sysctl で変えられる | `sysctl_needs_no_capability` |

## ほかの Namespace に使えるか

`power.lyr` と `reach.lyr` の証明は、ホスト名に触れていない。Namespace に入る条件が同じ種類なら、そのまま使える見込みがある。

Linux 6.12 の `setns` の条件を、種類ごとにソースで比べた。

| 種類 | 共通の条件 | 追加の条件 | 2 つの証明 |
| --- | --- | --- | --- |
| UTS、Network、IPC、cgroup | 移る先と自分の User Namespace に権限がある | 無し | そのまま使える見込み |
| Mount | 同じ | `CAP_SYS_CHROOT` も要る。root と作業ディレクトリをほかと共有していると断られる | 条件が増えるだけなので、「入れない」側は使える見込み |
| PID | 同じ | 今居る所か、その子孫にしか入れない。移るのは自分ではなく、次に作る子である | 「所属先」の意味が違うので、モデルを足す必要がある |
| User | 移る先だけを見る | 今居る所には入れない。スレッドが複数だと断られる | 別の概念として、`linux.lyr` に入れてある |

根拠は、各ソースの `*_install` 関数である（[UTS](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname.c)、[Network](https://github.com/torvalds/linux/blob/v6.12/net/core/net_namespace.c)、[Mount](https://github.com/torvalds/linux/blob/v6.12/fs/namespace.c)、[PID](https://github.com/torvalds/linux/blob/v6.12/kernel/pid_namespace.c)、[User](https://github.com/torvalds/linux/blob/v6.12/kernel/user_namespace.c)）。

共通なのは「入る」までである。**入らずに中身へ触る方法**は、種類ごとに違う。UTS では名前のコピーだけで済んだ。Mount では、マウントの伝わり方、開いたままのディレクトリの fd、`/proc/PID/root` がこれに当たり、UTS の証明からは何も言えない。

今の `linux.lyr` は、Namespace を 1 種類だけ扱う。2 種類目を足すときに、`namespace_of` を種類ごとの写像にする必要がある。

## モデルを 1 行変えるとどの証明が落ちるか

`check.sh` が実際に 1 行ずつ変えて確かめる。

| 変更 | 落ちる証明 |
| --- | --- |
| 最初の操作を `sethostname` にする | `every_event` |
| 失敗しても続ける | `every_event` |
| 必ず失敗する | P3 |
| 書き込みを事象に残さない | `write_is_recorded` |
| `setns` が、移る先への権限を見ない | `entering_stays_powerless` |
| `setns` が、自分の User Namespace への権限を見ない | `opened` |
| どの Task でも覗ける | `unreachable_lasts` |
| 権限を捨てても残る | `dropping_adds_no_power` |
| 新しい User Namespace を作ると、最初の User Namespace の権限を得る | `new_user_stays_sound` |
| sysctl の書き込みを記録しない | `write_needs` |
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
| 失敗した操作は、状態を変えない | 実機で、上限による `unshare` の失敗と、権限不足と長さ超過による `sethostname` の失敗を確認。ほかの失敗は未確認 |
| 新しい ID は、存在する namespace の ID と重ならない | 未確認。Linux の inode 番号は、消えた namespace のものが再利用されうる。ホストの namespace は、ホストのプロセスが使い続けるので消えない、と考えている |
| 待機と `execve` は、状態を変えない | 未確認 |
| 権限は `capable` の 3 つの規則で決まる | [`cap_capable`](https://github.com/torvalds/linux/blob/v6.12/security/commoncap.c)。7 通りの場合を実機でも確認 |
| `setns` は、移る先と自分の User Namespace の両方に権限を求める | [`utsns_install`](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname.c)。実機でも確認 |
| sysctl は権限を見ず、書く時点の所属先を変える | [`utsname_sysctl.c`](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname_sysctl.c)。実機でも確認 |
| fd table を共有する Task は、相手が開いた fd を使える | 実機で確認。`CLONE_FILES` の子が、親の開いた fd で `setns` し、親の名前を変えた |

「実機」は、Linux 6.18.35 の x86-64 コンテナを Mac の Rosetta で動かした環境を指す。

`unshare` の失敗を無視する反例は、実機でも起きた。namespace の上限を 0 にして `unshare` を失敗させ、そのまま `sethostname` を呼ぶと、親の名前が `leaked` に変わった。

## 実装との対応が未確認の部分

- `runtime/` が、`model.lyr` の `launch` のとおりに動くこと。今の lyrun に `create` / `start` は無い。ホスト名は固定の `lyrun` で、要求された名前は受け取らない
- 実装が呼んだ syscall と、モデルの履歴が一致すること。P1 を実装について言うには、この対応が要る。`/proc/<pid>/ns/uts` の照合で分かるのは P2 だけである
- Lyren の証明の検査器が正しいこと。Lyren は開発途中で、検査器自体は証明されていない

## モデルに無いもの

- `fork`、`clone`、`ptrace`。グループは最初から決まった Task の集まりで、途中で増えない
- グループの Task がほかの Task を操って、代わりに書かせること。モデルの「変えられない」は、グループの Task 自身の書き込みについて言う
- ユーザーの切り替え、`execve` で権限を得ること、ファイルに付いた権限。`sys_admin` は「今ある、または取り戻せる」の意味なので、`drop_admin` は二度と取り戻せない捨て方を指す
- `/proc/PID/ns` 以外から Namespace の fd を得る方法。pidfd を `setns` に渡す方法や、bind mount したファイルがこれに当たる
- 覗けるかどうか（`may_open`）と、sysctl に書けるかどうかの変化。Linux では、PID Namespace、マウント、Credential で変わる。モデルでは最初に決まった値のまま変わらない
- 名前を読むこと。分離しただけでは、コピーされたホストの名前を読める

`may_open` が変わらないことは、「手段が無い」の定理にだけ影響する。「権限が無い」の定理は `may_open` を使わない。

## 次に決めること

1. 2 種類目の Namespace を何にするか。**Network を勧める。** `setns` の条件が UTS と同じなので、2 つの証明がそのまま使えるかだけを試せる。Mount はその後がよい
2. `fork` と `may_open` の変化を、モデルに足すか。Mount と PID には要る
3. P1 を実装につなぐ方法。候補は、syscall の記録を取ってモデルの履歴と照合することである

## 参照

[uts_namespaces(7)](https://man7.org/linux/man-pages/man7/uts_namespaces.7.html)、[unshare(2)](https://man7.org/linux/man-pages/man2/unshare.2.html)、[sethostname(2)](https://man7.org/linux/man-pages/man2/sethostname.2.html)
