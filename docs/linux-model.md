# Linux の形式モデル

Linux のカーネルオブジェクトと、その参照関係、操作の意味を Lyren で形式化する。コンテナの隔離性は、その結果として導く。

モデルは [`proof/linux/`](../proof/linux/) にある。以前のモデルは、証明したい定理から逆算したものだったので、置き換えて消した。

## 今あるもの

| 層 | 状態 | 定義（`model/`） |
| --- | --- | --- |
| 1. Kernel Objects | **できた** | `objects.lyr`、`uid_maps.lyr` |
| 2. LinuxState | **できた** | `state.lyr`、`well_formed.lyr`、`updates.lyr` |
| 3. Access Control | **できた** | `capable.lyr`、`access.lyr`、`environment.lyr` |
| 4. Operational Semantics | **できた** | `operations.lyr`、`syscalls.lyr`、`privileges.lyr`、`execve.lyr`、`history.lyr` |
| 5. Runtime | **できた**。ただし、モデルにある syscall の分だけ | `runtime.lyr` |
| 6. Properties | **できた**。UTS、Network、Mount、IPC、PID の Namespace について | `container.lyr` |
| 7. Proofs | 1〜6 の範囲で**できた** | |

### フォルダの分け方

| フォルダ | 中身 | 読むとき |
| --- | --- | --- |
| `model/` | Linux の定義。証明は無い | モデルを知りたい。上の表の順に読む |
| `theorems/` | モデルについて言えたこと | 結論を知りたい。各ファイルの先頭が定理である |
| `examples/` | 具体的な状態と実行 | 動きを例で見たい。`running.lyr` から読む |
| `proofs/` | 定理を支える証明 | 証明を直す |

`proofs/calls/` は syscall ごとの証明、`proofs/moves/` は呼び出し 1 回についての証明、`proofs/confinement/` は閉じ込めの証明、`proofs/launch/` は起動手順の証明である。証明が細かく分かれているのは、検査器の上限（E39）がファイルごとに決まっているためである。上限には、読み込んだ先の定理の文面も入る。

`check.sh` は、全部を検査し、モデルを 1 行ずつ壊す試験も行う。

## Identity、Value、Reference

ID を与えるのは、次のどちらかに当たるものだけである。

- 共有されたまま書き換わる
- カーネルが、同じ実体かどうかを比べる

それ以外は、オブジェクトの中の値にする。共有していてもコピーしていても、違いが観測できないためだ。
PID と fd の番号は ID ではなく、名前である。PID は PID Namespace、fd は fd table と組み合わせて初めて意味を持つ。

```mermaid
flowchart LR
    Task["Task<br/>credential (値)"]
    Table["fd table<br/>fd の番号 → 開いたファイル"]
    File["開いたファイル<br/>position"]
    NS["Namespace k<br/>content (値)"]
    User["User Namespace<br/>creator, depth"]

    Task -->|file_table| Table
    Task -->|"namespaces k"| NS
    Task -->|"credential.within"| User
    Table -->|descriptor_entry| File
    File -->|namespace_file| NS
    File -->|user_namespace_file| User
    NS -->|owner| User
    User -->|parent| User
```

矢印は `model/state.lyr` の `directly_references` が持つ 8 種類の参照で、これ以外に参照は無い。`k` は `uts`、`network`、`mount`、`ipc`、`pid_for_children` のどれかである。
Task を指す矢印は無い。Task は、参照されて生きるのではなく、動いているから生きている。

## Linux との対応

リンクは Linux 6.12 のソースを指す。

### オブジェクト

| モデル | Linux | 残した情報 | ID を持つ理由 |
| --- | --- | --- | --- |
| `task_object` | [`task_struct`](https://github.com/torvalds/linux/blob/v6.12/include/linux/sched.h) | Credential、Namespace、fd table、`no_new_privs` | 状態が書き換わる。操作の主体になる |
| `namespace uts` | [`uts_namespace`](https://github.com/torvalds/linux/blob/v6.12/include/linux/utsname.h) | 所有者、ホスト名 | 共有したまま名前が書き換わる |
| `namespace network` | [`net`](https://github.com/torvalds/linux/blob/v6.12/include/net/net_namespace.h) | 所有者 | 共有したまま中身が書き換わる |
| `namespace mount` | [`mnt_namespace`](https://github.com/torvalds/linux/blob/v6.12/fs/mount.h) | 所有者 | 同上 |
| `namespace ipc` | [`ipc_namespace`](https://github.com/torvalds/linux/blob/v6.12/include/linux/ipc_namespace.h) | 所有者 | 同上 |
| `namespace pid_for_children` | [`pid_namespace`](https://github.com/torvalds/linux/blob/v6.12/include/linux/pid_namespace.h) | 所有者 | 同上 |
| `user_namespace` | [`user_namespace`](https://github.com/torvalds/linux/blob/v6.12/include/linux/user_namespace.h) | 親、作ったユーザー、深さ、作った人が `CAP_SETFCAP` を持っていたか | 権限の判定が、同じ実体かどうかを比べる |
| `file_table` | [`files_struct`](https://github.com/torvalds/linux/blob/v6.12/include/linux/fdtable.h) | fd ごとの参照と close-on-exec | `CLONE_FILES` で共有したまま書き換わる |
| `open_file` | [`file`](https://github.com/torvalds/linux/blob/v6.12/include/linux/fs.h) | 何を指すか、位置 | `dup` や `fork` の後も位置を共有する |

### 値

| モデル | Linux | 値にしてよい理由 |
| --- | --- | --- |
| `credential` | [`cred`](https://github.com/torvalds/linux/blob/v6.12/include/linux/cred.h) | Task の `cred` は書き換えず、新しいものに差し替える（[`commit_creds`](https://github.com/torvalds/linux/blob/v6.12/kernel/cred.c)）。共有しているかどうかは見えない |
| 無し | [`nsproxy`](https://github.com/torvalds/linux/blob/v6.12/include/linux/nsproxy.h) | 理由は同じ。Task が Namespace を直接指す形にした |
| `descriptor_entry` | fd table の中のポインタとビット | close-on-exec は、開いたファイルではなく fd に付く |
| `user_id` | `kuid_t` | カーネルから見たユーザーである。User Namespace の中で見える番号ではない |
| `uid_map` | [`uid_gid_map`](https://github.com/torvalds/linux/blob/v6.12/include/linux/user_namespace.h) | 一度書かれたら変わらない。オブジェクトを参照もしない |

### 捨てた情報

| 捨てたもの | 捨ててよい理由 | 必要になるとき |
| --- | --- | --- |
| 参照カウント | 参照からたどれるかどうか（`alive`）で導ける | 循環参照や解放漏れを扱うとき |
| ロック | syscall を 1 ステップで扱うと仮定した | 競合を扱うとき |
| Namespace の inode 番号 | カーネルの判定は、番号ではなく実体を比べる | `/proc/PID/ns` の番号で照合する検査を扱うとき。番号は再利用されうる |
| fsuid と euid の区別 | 2 つは同じと仮定する。違いは `setfsuid` でしか作れない | `setfsuid` を足すとき |
| `CAP_SYS_ADMIN`、`CAP_SYS_PTRACE`、`CAP_SETUID`、`CAP_SETFCAP`、`CAP_SETPCAP` 以外の capability | 今ある判定では、この 5 つだけを使う | Mount を足すとき。`CAP_SYS_CHROOT` も要る |
| secure bits | 効くかどうかを Environment から与える | 「ずっと付いていない」と言いたくなったとき |
| 開いたファイルの `f_cred` と flags | `setns` と sysctl への書き込みの判定は、開いた時ではなく使う時の Credential を見る | 開いた時の Credential を見るファイルを扱うとき。`/proc/PID/uid_map` は見るが、開く、書く、閉じるを 1 つの操作にしたので要らない |
| 対応表の上限。340 行までと、32 bit の番号 | 超えると、Linux は書き込みを断る。モデルは許す | 上限に近い対応表を扱うとき |
| 親子関係（PPID） | 親が終わると付け替わるので、子孫の集まりは状態から分からない | 「コンテナの Task の集まり」は、操作の履歴から決める |
| スレッドグループ | 今の範囲に、スレッドを区別する操作が無い | User Namespace への `setns` を足すとき。複数スレッドだと断られる |
| ゾンビ | 終了した Task は fd table と Namespace をもう手放している。回収までをまとめて「消えた」とする。PID の番号を扱わないので、これで足りる | 終了から回収までの間の、PID や User Namespace を扱うとき |
| fd table を持たない Task | カーネルスレッドなどに限られる | それらを扱うとき |
| Network、Mount、IPC、PID の Namespace の中身 | `setns` の判定に使わない | 通信、ファイル、プロセスの隔離を扱うとき |
| Task が居る PID Namespace | `unshare` と `setns` は、これを変えない。`clone` で生まれた Task では、`pid_for_children` と同じである | 見えるプロセスや PID の番号を扱うとき |

### PID の Namespace

`nsproxy` が持つのは、Task が居る PID Namespace ではない。次に作る子が入る PID Namespace である。
モデルの種類も `nsproxy` に合わせて、`pid_for_children` と名付けた。
`confined` が PID について言うのも、子が入る先のことである。

### 種類によって Linux の方が狭いところ

モデルは、どの種類の Namespace も同じ規則で扱う。Linux は、次の場合にも断る。

- `unshare` で PID Namespace を作った Task が、子を作る前にもう一度作る
- 呼んだ Task の PID Namespace の子孫ではない PID Namespace に、`setns` で入る
- PID Namespace を 32 段より深く作る
- `CAP_SYS_CHROOT` を持たない Task や、root と cwd をほかの Task と共有する Task が、Mount Namespace に `setns` で入る

モデルはどれも許すので、起こりうる実行はモデルの方が多い。そのため、安全性の定理はこの違いで崩れない。
Mount Namespace への `setns` は、Task の root と cwd も変える。モデルには root と cwd がまだ無いので、この変化は表れない。

### UID の対応表

対応表は、User Namespace のオブジェクトの中ではなく、`linux_state` の別の表 `uid_maps` に置く。User Namespace は作った後に変わらないが、対応表だけは後から書かれるためである。
分けたので、「User Namespace は変わらない」という既存の定理は弱めずに済んだ。

- 行の順番は `/proc/PID/uid_map` と同じで、中の番号、外の番号、個数である
- 書き込むときの外の番号は、親の User Namespace で数える。カーネルは、それを親の対応表でカーネルから見たユーザーに直して持つ
- 表に無い User Namespace は、まだ書かれていない。中の番号は、どのユーザーにも当たらない
- `booted` の最初の User Namespace は、番号を 10 個だけ持つ。Linux では 32 bit のすべてである。大きな数にすると、例の検査が検査器の上限（E39）に当たる

## 寿命

オブジェクトは、参照されなくなっても表に残る。その代わり、`alive` が「動いている Task からたどれる」ことを表す。Linux が解放するのは、`alive` でないものである。

- 表に何も無い ID が、まだ使われていない ID である。一度使った ID は、どの種類でも表に残る
- 終了した Task は `finished` として残る。これは Linux に無い、モデルだけの記録である。使われていない ID との区別にだけ使う
- `alive_implies_id_used`: `well_formed` な状態では、`alive` なオブジェクトは必ず存在する。解放後の参照が無いことに当たる

`alive` は、Linux でオブジェクトが残る条件より狭い。Linux では、bind mount や、送信中でまだ受け取られていない fd も、オブジェクトを生かす。
そのため「`alive` なら残っている」は言えるが、「`alive` でないから解放された」は、これらが無い場合に限る。

### 途中も生きていたか

最後の状態で `alive` でも、途中もずっと生きていたとは限らない。基本の更新だけなら、死んだ Namespace を開き直して生き返らせることができる（`raw_updates_can_revive_namespace`）。
しかもその最後の状態は、正しい順序で作った状態と等しい。最後の状態を見ても、違いは分からない。

Linux では、参照カウントが 0 になった実体は戻らない。たとえば [`maybe_get_net`](https://github.com/torvalds/linux/blob/v6.12/include/net/net_namespace.h) は、0 なら取得に失敗する。
モデルでは、これを更新の条件や `well_formed` には入れない。次の定理として、`theorems/lasting.lyr` の `reachable_cannot_revive_used_id` で証明した。

> 1 ステップの後に生きているものは、直前にも生きていたか、そのステップで作られたものである

この定理から、始めと終わりで生きているオブジェクトは、途中でもずっと生きていたと言える。ただし、生存を見るのは、syscall の境目だけである。

この定理は、`alive` の起点に漏れが無いかの試験にもなる。送信中の fd や bind mount を扱う操作を足すときに、それらを起点に入れ忘れると、証明できなくなる。

### ID の再利用

役割を 3 つの層に分ける。

| 層 | 役割 | 状態 |
| --- | --- | --- |
| LinuxState | 使った ID を表に残す | できた |
| Environment | 新しい ID の候補を示す。使用済みの候補は syscall が拒む | できた |
| syscall の列 | 同じ ID が 2 度作られないことを、定理として示す | できた（`syscall_creates_only_previously_unused_ids`） |

候補が使用済みかどうかは、状態の表から判定する。

PID の番号は、Linux で実際に再利用される。PID は ID ではなく名前なので、PID Namespace を足すときに、番号から Task を引く表で表す。

表は無限に埋められるので、使われていない ID が無い状態も `well_formed` である。その状態では、新しいものを作る syscall がすべて `ENOMEM` で失敗する。到達できる状態に必ず残っていることは、まだ示していない。

## well_formed

`well_formed` は、次の 3 つだけを言う。隔離については何も言わない。

1. どのオブジェクトの参照先も、存在する
2. 親の無い User Namespace は深さ 0 で、ほかは親より 1 深い。そのため、親をたどると必ず終わる
3. 親の無い User Namespace は 1 つしかない。Linux の [`init_user_ns`](https://github.com/torvalds/linux/blob/v6.12/kernel/user.c) に当たる

「effective な権限は permitted に含まれる」は入れていない。Linux では常に成り立つが、参照の正しさとは別の話なので、値についての不変条件として、別の段階で扱う。

| 証明したこと | 名前 |
| --- | --- |
| `well_formed` な状態がある。空の状態と、起動直後の小さな Linux | `empty_is_well_formed`、`booted_is_well_formed` |
| `well_formed` でない状態も書ける。無いものを指す Task | `dangling_is_not_well_formed` |
| 全部を共有する 2 つの Task は、何も隔離されていないが `well_formed` である | `sharing_is_well_formed` |
| 参照のグラフと `well_formed` の定義は食い違わない | `reference_target_in_set` |

### 更新ごとの保存

状態を変える最小の更新は 6 つある。syscall は、これらを組み合わせて書く。更新そのものは、その Task に許されているかを問わない。

| 更新 | 使う場面 | `well_formed` が保たれる条件 |
| --- | --- | --- |
| `put_task` | `clone`、`setns`、`unshare`、権限を捨てる | 新しい値の参照先がすべてある |
| `mark_task_finished` | 終了 | 無し |
| `put_namespace` | Namespace を作る、ホスト名を変える | 所有者がある |
| `put_user_namespace` | User Namespace を作る | ID がまだ使われておらず、深さが親と合う。親が無いなら、ほかに親の無いものが無い |
| `put_file_table` | fd を開く、閉じる、送る、表をコピーする | 指しているファイルがすべてある |
| `put_open_file` | ファイルを開く、読み進める | 指している先がある |

syscall ごとの保存は、`theorems/lasting.lyr` の `reachable_preserves_well_formed` で証明した。

### 到達できる状態との違い

`well_formed` は、参照の構造が正しいことだけを言う。起動直後の状態から syscall を重ねて到達できる、とは言わない。
たとえば、effective が permitted を超える Credential を持つ状態も `well_formed` である。Linux では、この状態には到達できない。

到達できる状態は、`model/history.lyr` の `reachable` で帰納的に定義した。`well_formed` な状態から到達できる状態は、`well_formed` である（`reachable_preserves_well_formed`）。下の例が示しているのは `well_formed` までで、到達できることは示していない。起動の例（`examples/launch/`）だけは、起動直後の状態から到達できることを示している。

### 共有、コピー、寿命の例

| 例 | 結果 | 名前 |
| --- | --- | --- |
| fd table を共有し、片方がファイルを開く | もう片方にも見える | `new_descriptor_visible_in_shared_table` |
| fd table をコピーし、片方がファイルを開く | もう片方には見えない | `new_descriptor_absent_from_copied_table` |
| fd table をコピーし、片方が読み進める | もう片方の位置も進む | `copied_table_shares_position` |
| Namespace に居る最後の Task が終わる | Namespace は `alive` でなくなる | `namespace_ends_with_its_task` |
| 終わる前に、ほかの Task が fd を開いていた | 開く前、開いた後、終わった後のどの状態でも `alive` | `descriptor_keeps_namespace` |
| 終わった後に、ほかの Task が fd を開く。Linux では起きない | 生き返る。最後の状態は上の例と等しい | `raw_updates_can_revive_namespace` |

## Access Control

誰が何をしてよいかを、状態から計算する。ここでは状態を変えない。

### capability が届く範囲

`has_capability` は、Task が User Namespace に対して capability を持つ理由を表す。理由は 3 つしかない。

| 理由 | 意味 |
| --- | --- |
| `own` | 自分の居る User Namespace では、effective にある capability を持つ |
| `as_creator` | 自分が作った子の User Namespace では、すべての capability を持つ。作った場所に居る間だけである |
| `from_above` | 親に対して持つ capability は、子に対しても持つ |

`check_capability` は、Linux の [`cap_capable`](https://github.com/torvalds/linux/blob/v6.12/security/commoncap.c) と同じように、親をたどって答えを計算する。次のことを証明した。

| 証明したこと | 名前 |
| --- | --- |
| 計算が「持つ」と答えたら、必ず理由がある | `check_capability_sound` |
| `well_formed` な状態では、理由があれば計算も「持つ」と答える | `check_capability_complete` |
| capability は、自分より浅い User Namespace には届かない | `only_from_above`、`check_rejects_shallower_namespace` |
| User Namespace を作ったユーザーは、そこですべての capability を持つ | `creator_has_capability` |

`cap_capable` は、深さを比べて途中で打ち切る。モデルの計算には、この打ち切りが無い。`only_from_above` から、打ち切っても答えが変わらないことが分かる。

### 判定

| 判定 | Linux | 状態から導く部分 | Environment に聞く部分 |
| --- | --- | --- | --- |
| `may_create_namespace` | [`unshare_nsproxy_namespaces`](https://github.com/torvalds/linux/blob/v6.12/kernel/nsproxy.c) | 所有者になる User Namespace に `CAP_SYS_ADMIN` を持つ | 無し |
| `may_create_user_namespace` | [`create_user_ns`](https://github.com/torvalds/linux/blob/v6.12/kernel/user_namespace.c) | 今居る所の深さが 32 以下 | `can_make_user_namespace` |
| `may_enter_namespace` | [`utsns_install`](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname.c)、[`netns_install`](https://github.com/torvalds/linux/blob/v6.12/net/core/net_namespace.c) | 移る先の所有者と、今居る User Namespace の両方に `CAP_SYS_ADMIN` を持つ | 無し |
| `may_enter_user_namespace` | [`userns_install`](https://github.com/torvalds/linux/blob/v6.12/kernel/user_namespace.c) | 今居る所ではなく、移る先に `CAP_SYS_ADMIN` を持つ | `single_thread_and_private_fs` |
| `may_set_hostname` | [`sethostname`](https://github.com/torvalds/linux/blob/v6.12/kernel/sys.c) | 自分の UTS Namespace の所有者に `CAP_SYS_ADMIN` を持つ | 無し |
| `may_write_hostname_file` | [`test_perm`](https://github.com/torvalds/linux/blob/v6.12/fs/proc/proc_sysctl.c) | ユーザーが、最初の User Namespace の 0 番である | `can_write_proc_sys` |
| `may_open_task_namespace` | [`__ptrace_may_access`](https://github.com/torvalds/linux/blob/v6.12/kernel/ptrace.c)、[`cap_ptrace_access_check`](https://github.com/torvalds/linux/blob/v6.12/security/commoncap.c) | 自分自身か、`CAP_SYS_PTRACE` を持つか、対等な相手である | `shows_task` |
| `may_adjust_uid_map` | [`proc_uid_map_write`、`map_write`](https://github.com/torvalds/linux/blob/v6.12/kernel/user_namespace.c) | 対象の User Namespace か、その親に居る。対象に `CAP_SYS_ADMIN` を持つ | `can_open_other` |
| `may_take_user` | [`__sys_setresuid`](https://github.com/torvalds/linux/blob/v6.12/kernel/sys.c) | 今の effective、real、saved のどれかと同じユーザーになるか、今居る User Namespace に `CAP_SETUID` を持つ | 無し |
| `may_map_users` | [`new_idmap_permitted`、`verify_root_map`](https://github.com/torvalds/linux/blob/v6.12/kernel/user_namespace.c) | 下に書いた | 無し |

`may_map_users` は、次の 2 つをどちらも求める。

- 親の 0 番を渡すなら、`CAP_SETFCAP` が要る。外から書くときは、書く人が親に対して持つ必要がある。中から書くときは、User Namespace を作った人が、作った時に持っていた必要がある
- 作った人が自分の番号を 1 つだけ渡すか、親に対して `CAP_SETUID` を持つ

「対等な相手」とは、相手の effective、real、saved のユーザーがどれも自分と同じで、User Namespace も同じで、相手の permitted をすべて自分の effective に持つことである。

判定では、Environment は断ることしかできない。状態が断ったものを、Environment が許すことはない。`/proc/PID/ns` については `may_open_requires_inspection_permission` で証明した。ほかの判定も同じ形で書いてある。

### 分かったこと

`examples/access_state.lyr` の状態で確かめた。権限の無いユーザー 7 が User Namespace を 1 つ作り、その中に UTS Namespace を 1 つ作った状態である。

| 分かったこと | 名前 |
| --- | --- |
| 権限が無くても User Namespace は作れる。その中になら UTS Namespace も作れる | `makes_a_user_namespace`、`makes_a_uts_namespace_there` |
| 作った UTS Namespace への権限があっても、外からは入れない | `uts_namespace_is_closed` |
| 先に User Namespace に入れば、入れる | `user_namespace_is_open`、`uts_entry_preconditions_hold` |
| 中ではすべての capability を持つが、ホストの名前は変えられず、ホストの UTS Namespace にも入れない | `host_sethostname_permission_denied`、`host_uts_entry_permission_denied` |
| capability をすべて捨てた root は `sethostname` を呼べない。しかし `/proc/sys/kernel/hostname` には書ける | `root_needs_no_capability_for_the_file` |
| capability を捨てた root は、全権の root の `/proc/PID/ns` を開けない。同じように捨てた root のものは開ける | `only_equals_are_open` |

最後の 2 つから、capability を捨てるだけではホスト名を守れないことが分かる。UTS Namespace を分けるか、`/proc/sys` を書けないようにするか、ユーザーを変える必要がある。

同じことを実機（Linux 6.18.35 のコンテナ）でも試し、上の表のすべてで答えが一致した。
モデルの根拠にしたソースは 6.12 なので、実機とはバージョンが違う。

### モデルに無いもの

- pidfd を渡す `setns`。複数の Namespace に 1 度で移れる
- LSM による判定。Environment が断る場合として扱う
- 実際の判定の順番と、返すエラー番号。`evaluate_syscall` を書くときに決める

## Operational Semantics

`model/syscalls.lyr` にある。

```
evaluate_syscall    : environment -> linux_state -> task_id -> syscall -> (outcome, operations)
state_after_syscall = operations を順に適用した状態
```

`operations` は操作の列である。操作は状態の変化の報告ではなく、原因である。そのため、操作の無い変化は起こらない。
失敗したときも `operations` を返せる。「失敗したら状態は変わらない」は、型では決めていない。

### syscall と Linux の対応

| モデル | Linux | すること |
| --- | --- | --- |
| `clone` | `clone(2)` | 新しい Task を作る。Namespace と fd table は、共有するか新しく作る |
| `unshare` | `unshare(2)` | `clone` と同じものを作り、呼んだ Task に渡す |
| `setns` | `setns(2)` に `/proc/PID/ns` の fd を渡す | fd が指す Namespace に入る |
| `sethostname` | `sethostname(2)` | 自分の UTS Namespace に名前を書く |
| `write_hostname_file` | `/proc/sys/kernel/hostname` を開き、書き、閉じる | 同じ書き込みを、別の権限の判定で行う |
| `write_uid_map_file` | `/proc/PID/uid_map` を開き、全部の行を 1 度に書き、閉じる | 対象の Task の User Namespace に、対応表を書く。1 度だけ成功する |
| `open_namespace` | `/proc/PID/ns/*` を開く | 開いたファイルを作り、fd を 1 つ使う |
| `open_other` | それ以外のファイルや FIFO を開く | 開いたファイルを作り、fd を 1 つ使う。close-on-exec は fd に付く。何を開いたかは区別しない |
| `close` | `close(2)` | fd を 1 つ空ける |
| `close_on_exec_from` | `close_range(2)` に `CLOSE_RANGE_UNSHARE` と `CLOSE_RANGE_CLOEXEC` を渡す | 自分だけの fd table を作り、ある番号以降の fd すべてに close-on-exec を付ける |
| `capset` | `capset(2)` | permitted と effective を減らす。inheritable は増やせることもある |
| `prctl` | `prctl(2)` の `PR_SET_NO_NEW_PRIVS`、`PR_CAPBSET_DROP`、`PR_CAP_AMBIENT` | `no_new_privs` を付ける。bounding から 1 つ落とす。ambient を変える |
| `setresuid` | `setresuid(2)` に同じ番号を 3 つ渡す | ユーザーを変える。対応表に無い番号は `EINVAL` になる |
| `execve` | `execve(2)` | Credential を計算し直す。close-on-exec の付いた fd を閉じる |
| `exit` | `exit(2)` | Task を終える |

`clone` と `unshare` で User Namespace も作るときは、先に User Namespace を作る。ほかの Namespace は、その中の権限で作る。
新しい UTS Namespace は、元の名前を写して始まる。

### `execve`

計算は `model/execve.lyr` にあり、[`cap_bprm_creds_from_file`](https://github.com/torvalds/linux/blob/v6.12/security/commoncap.c) の順番に合わせた。分かったことを `examples/execve.lyr` に書いた。

- root は、capability をすべて捨てても、`execve` で bounding の分を取り戻す。`no_new_privs` が付いていれば取り戻せない
- root でない Task は、普通のプログラムを `execve` すると capability を失う。ambient の分だけは残る
- set-user-ID のファイルは、effective と saved のユーザーを変える。real は元のままである

失敗には 2 種類ある。引き返せなくなる前の失敗は、何も変えない。その後の失敗は、Task を終わらせる。どちらになるかは Environment が決める。

モデルの `execve` と `close_on_exec_from` は、fd table を必ず新しく作る。Linux は、共有していなければ元のものを使い続ける。その場合は元の表をほかの誰も見ていないので、違いは観測できない。

### 証明したこと

どれも、あらゆる Environment と、あらゆる syscall の列について成り立つ。`reachable start later` は、`start` から syscall を 0 回以上呼んで `later` に着けることを表す。1 回ずつのつながりは `syscall_transition` で、状態の変わらない失敗も 1 回に数える。

| 定理 | 意味 |
| --- | --- |
| `reachable_preserves_well_formed` | 参照の正しい状態から始めれば、参照は壊れない |
| `reachable_cannot_revive_used_id` | 一度死んだオブジェクトは、生き返らない |
| `syscall_creates_only_previously_unused_ids` | 一度使った ID で、新しいオブジェクトは作られない |
| `a_map_stays` | 一度書かれた対応表は、誰が何を呼んでも変わらない |
| `no_second_write` | 対応表があれば、次の書き込みは `EPERM` になる。中身が同じでも、誰が書いても変わらない |
| `only_numbers_of_the_parent` | 書けた対応表の外の番号は、すべて親の対応表にある |
| `others_leave_it` | ほかの Task が何を呼んでも、Task の Credential、Namespace の所属、`no_new_privs` は変わらない。変わるのは、終わったことになる場合だけである |
| `nothing_is_gained` | `setresuid` で permitted は増えない。secure bits がどうなっていても成り立つ |
| `leaving_root_drops_everything` | 中の 0 番からほかの番号に変わると、permitted と effective は空になる。secure bits が 2 つとも無いときに限る |
| `a_program_stays_in_the_limit` | `no_new_privs` が付き、permitted が上限に収まる Task が `execve` に成功すると、その直後の permitted と effective も上限に収まる |
| `permitted_sethostname_emits_write` | 許された `sethostname` は、元の名前が同じでも必ず書く |
| `syscall_preserves_task_reference_closure` と `a_call_is_bounded` | 下に書く「閉じた集合」の外には出ない |

`reachable_cannot_revive_used_id` から、2 つの時点で生きているオブジェクトは、その間も生きていたと言える。
「途中も生きていたか」を別に記録する必要は無くなった。

`syscall_preserves_task_reference_closure` は、隔離性の証明の土台になる。次の 2 つを満たすオブジェクトの集合を考える。

- 動いている Task を、すべて含む
- 中のオブジェクトが参照するものも、すべて含む

syscall が作るものもこの集合に入るなら、どの syscall の後でも、集合はこの 2 つを満たす。

コンテナだけの集合は、ホストの Task を含まないので、このままでは扱えない。コンテナについては、次の節の「閉じ込め」を使う。

証明は次の順に積み上がる。

1. `proofs/calls/rules.lyr`: syscall ごとに示すこと（`syscall_proof_obligations`）。同じフォルダのほかのファイルが、それを 1 つずつ示す
2. `proofs/calls/bounds.lyr`: どの syscall でも同じ形になる結論。`every_call.lyr` が、全 syscall をまとめる
3. `proofs/moves/`: 呼び出し 1 回で保たれること
4. `theorems/lasting.lyr`: 呼び出しの列についての定理

### ID は Environment が選び、使用済みなら失敗する

前の設計では、「Environment は使われていない ID を選ぶ」と仮定するつもりだった。今は仮定していない。
Environment は候補を `candidates` で示すだけである。候補が使用済みなら、syscall は資源が足りないときと同じように失敗する。

- 定理に前提が要らなくなり、すべての Environment で成り立つ
- 前提を満たす Environment が無くて、定理が空振りになる心配も無い

ID の候補が使用済みなら `ENOMEM`、fd の番号が使用済みなら `EMFILE` を返す。
Linux は、空いている中で最小の fd を選ぶ。モデルは、空いていればどれでも許す。Linux の動きはその 1 つなので、定理は Linux にも当てはまる。

### 変化、操作、観測を分ける

| 概念 | 表し方 |
| --- | --- |
| 状態の変化 | 前後の状態を比べる。記録しない |
| 操作の発生 | 操作の列。これを基本にする |
| 外からの観測 | 状態のうち、その Task に見える部分。状態から導く |

「操作の列に無いオブジェクトは変わらない」だけでは、同じ値での上書きの記録漏れが見つからない。仮に「同じ名前なら操作を出さない」と `sethostname` を定義しても、次の状態は正しくなるからだ。これは 2 段階で防ぐ。

- **モデルの中:** `permitted_sethostname_emits_write` が、元の名前が何であっても書く操作が出ることを示す。上の誤った定義では証明できない。[Linux のソース](https://github.com/torvalds/linux/blob/v6.12/kernel/sys.c)も、元の名前と比べずに書き込む
- **モデルの外:** ソースとの対応と、実機での試験で確かめる

操作の列が Linux と一致することは、モデルの中では証明できない。ここは信頼する部分である。

### ホスト名の通知は状態である

`/proc/sys/kernel/hostname` を `poll` していると、同じ名前を書いたときにも通知が届く。実機（Linux 6.18.35 のコンテナ）で確かめた。

ソースでは、通知は[カウンタを 1 増やし、待っている Task を起こす処理](https://github.com/torvalds/linux/blob/v6.12/fs/proc/proc_sysctl.c)である。開いたファイルは最後に見た値を持ち、`poll` はその 2 つを比べる。
そのため、`poll` を扱うときは、カウンタをオブジェクトとして足す。すると、同じ名前での上書きでも状態が変わる。

### 非干渉性についての発見

ホスト名の通知は、UTS Namespace ごとに分かれていない。[`hostname_poll`](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname_sysctl.c) が、カーネル全体で 1 つしかないためだ。
別の UTS Namespace で名前を変えると、ホスト側の `poll` にも通知が届く。これも実機で確かめた。上のカウンタを足せば、モデルからも導けるはずである。

名前そのものは漏れない。しかし「コンテナの操作は、ホストから何も観測できない」という強い非干渉性は、Linux では成り立たない。
性質を定義するときは、「値が変わらない」と「何も観測できない」を分ける必要がある。

### Environment

状態から導けるものは、すべて Access Control で導く。Environment に置くのは、モデルに無い機能が決めることだけである。判定に使う部分は `model/environment.lyr` に書いた。新しい ID の候補も、ここにある。

| 判定 | 状態から導く部分 | Environment に置く部分 | 外せるとき |
| --- | --- | --- | --- |
| ほかの Task の `/proc/PID/ns` を開けるか | ユーザーと権限の比較 | その Task が `/proc` に見えるか。dumpable か。GID が同じか | PID Namespace と Mount を足したとき |
| 普通のファイルや FIFO、`/proc/PID/uid_map` を開けるか | 無し | 道の先にあり、開く権限があるか | Mount を足したとき |
| ホスト名の sysctl に書けるか | ユーザーが root か | `/proc/sys` が書き込める形で見えるか | Mount を足したとき |
| User Namespace を作れるか | 深さ | chroot の中か。ユーザーに対応する番号があるか。数の上限 | Mount を足したとき。番号があるかは対応表から導けるが、まだ移していない |
| `setresuid` で capability が残るか | 0 番から離れるか、0 番になるか | `SECBIT_KEEP_CAPS` と `SECBIT_NO_SETUID_FIXUP` が付いているか | secure bits を状態に足したとき |
| `execve` で何が起きるか | Credential の計算、fd | どのファイルに着くか。その set-user-ID と capability。実効 GID が変わるか。途中で死ぬか。作業ディレクトリの共有と tracer。`SECBIT_NOROOT` | Mount、GID、スレッドグループを足したとき |
| User Namespace に入れるか | 権限と、今居る所との違い | スレッドが 1 つか。`fs_struct` を共有していないか | スレッドグループを足したとき |
| 新しい ID | 使われていないこと | どれが候補になるか | 外さない。カーネルが選ぶ |
| 資源不足、LSM による拒否 | 無し | 起きるかどうか | 外さない |

Environment は、状態が変わると変わりうる。たとえば `/proc` を付け替えると、見える Task が変わる。そのため、次のようにする。

- `evaluate_syscall` の引数として、**1 ステップごとに**渡す。`linux_state` の中には置かない
- ずっと変わらないとは仮定しない。定理に要る場合は、「どのステップでも、その時の状態に対してこう答える」という前提として書く

前のモデルは `may_open` を状態の中に置き、どの操作でも変わらないとしていた。これは、書かれていない仮定だった。

### 実機で確かめたこと

Linux 6.18.35 のコンテナで、次の動きがモデルと一致した。

- 新しい UTS Namespace は、元の名前で始まる。そこで名前を変えても、元の名前は変わらない
- コピーした fd table には、後から開いた fd が見えない。共有した fd table には見える
- 同じ名前を書いても、書き込みの通知が届く

### 扱っていない syscall

- `dup` と、ソケットで fd を送ること
- `pidfd` を渡す `setns`
- `setresuid` に、違う番号や「変えない」を表す -1 を渡すこと
- `read` と `poll`
- `pipe`。lyrun は、起動のプログラムより前にだけ使う
- スレッドを作る `clone`

### GID

GID は状態に持たない。**「判定が GID を見ていないから」では、省く理由にならない。** Linux 6.12 では、次の 3 か所で GID が結果を変える。

| 場所 | GID の影響 | モデルでの扱い |
| --- | --- | --- |
| [`execve`](https://github.com/torvalds/linux/blob/v6.12/security/commoncap.c) | 新しい実効 GID が元の実 GID と違うと、setuid と同じ扱いになる。ambient が消え、permitted が切り詰められることがある | そう扱われるかどうかを Environment から与える |
| [`ptrace_may_access`](https://github.com/torvalds/linux/blob/v6.12/kernel/ptrace.c) | 同じユーザーでも、GID が違うと `/proc/PID/ns` を開けない | Environment の `shows_task` に含める |
| `gid_map` と `setgroups` | 書き込みが失敗することがある | 成否だけが問題になる。状態は変わらない |

`execve` で GID が働くと、capability は減るだけである。そのため、どちらの場合も許しておけば、「上限を超えない」という定理には足りる。
SGID の付いたファイルに限らない。実行する前から実 GID と実効 GID が違う Task でも起きる。

次のことを言いたくなったら、GID を状態に足す。

- ambient が `execve` の後も残ること
- グループの権限で、ファイルに触れること

fd を送れるようになると、Task が新しいオブジェクトに届く道が増える。隔離性を主張する前に、足すかどうかを決める必要がある。

## モデル全体の仮定

- **syscall は原子的である。** 1 回の呼び出しを 1 ステップで扱う。実際には途中にほかの Task の操作が入る。`/proc/sys/kernel/hostname` への書き込みは、読み取りと書き戻しの間でロックを手放す、とソースのコメントにある
- オブジェクトの ID は再利用されない。Linux では構造体のアドレスに当たる。アドレスは参照が無くなれば再利用されるが、その時には比べる相手が居ない
- **操作の列は Linux と一致する。** ソースと実機で確かめるもので、証明はしない
- カーネルにバグは無い

## Runtime と Properties

### コンテナの定義

Linux に「コンテナ」というオブジェクトは無い。モデルでは、User Namespace の木の中の場所で表す。

- `under now root u`: User Namespace `u` は、`root` そのものか、その子孫である
- `confined now root kinds t`: Task `t` の User Namespace は `root` の下にある。`kinds` で選んだ種類の Namespace も、`root` の下の User Namespace が所有している
- `outside now root k n`: Namespace `n` は存在し、その所有者は `root` の下に無い

`kinds` を引数にしたのは、ホストの Network を共有するような構成も表すためである。

この定義は、Task が持つ fd について何も言わない。権限は自分の居る User Namespace より上に届かないので、ホストの Namespace を指す fd を持っていても、そこには入れないためだ。
ソケットで fd を送る操作をモデルに足しても、この定義は変えなくてよいと考えている。その操作はまだ足していないので、証明はしていない。

### 起動手順

`launch` は、コンテナを起動する手順の 1 つである。lyrun は、Namespace を `clone` の 1 回で全部作るので、この手順とは違う。lyrun の手順は `proof/linux/runtime/` にある。

1. `unshare` で User Namespace を作る
2. `unshare` で、ほかのすべての種類の Namespace を作る
3. `sethostname` で名前を付ける
4. `clone` で子を作る

`runs t p start ready` は、Task `t` が手順 `p` のすべての呼び出しに成功し、`start` から `ready` に着いたことを表す。呼び出しの間に、ほかの Task が何をしてもよい。

### 証明したこと

| 定理 | 意味 |
| --- | --- |
| `confinement_lasts` | 閉じ込めた Task は、誰が何を呼んでも閉じ込められたままである |
| `children_too` | 閉じ込めた Task が作る Task も、閉じ込められている |
| `the_outside_is_safe` | 閉じ込めた Task の呼び出しは、外の Namespace を変えない |
| `outside_lasts` | 外にある Namespace は、ずっと外にある |
| `a_launch_confines` | 起動が成功すると、`start` で使われていなかった `root` の下に閉じ込められている |
| `the_host_is_safe` | 起動の後のどの時点でも、閉じ込めた Task の呼び出しは、`start` にあった Namespace を変えない |

`the_host_is_safe` の前提は、`start` が `well_formed` であることと、起動が成功したことだけである。

| 例 | 名前 |
| --- | --- |
| 起動が最後まで成功する実行がある。そのため、上の定理は空振りではない | `it_can_launch` |
| 起動の後、コンテナの名前だけが変わっている | `only_the_container_is_renamed` |
| UTS Namespace を分けないと、`sethostname` は断られるが、`/proc/sys/kernel/hostname` への書き込みでホストの名前が変わる | `a_shared_name_is_not_safe` |

最後の例は、ホストの root が User Namespace だけを分けた場合である。User Namespace は、ホスト名を守る条件として足りない。

### 言っていないこと

- ホストの Namespace の中身を読めないこと。示したのは、変えられないことだけである
- ホスト名の変更の通知が漏れないこと。Linux では、通知が UTS Namespace ごとに分かれていない
- ホストのファイルやプロセスが見えないこと。Mount と PID の Namespace は、新しいことと所有者だけを言い、中身をモデルに持っていない
- cgroup の隔離。cgroup はまだモデルに無い
- UID の対応表の書き込みと `execve` を含む起動手順。操作はモデルにあるが、`launch` は使っていない
- 実際の lyrun が、いつもこの手順のとおりに動くこと。次の節で照合したのは、いくつかの実行だけである

## 実装の記録と、モデルとの照合

実際の Linux での実行を外から記録し、同じ呼び出しについてモデルが言うことと比べる。

`runtime/observe.c` は、lyrun を外から `ptrace` で止めながら動かし、次のことを書き出す。lyrun には手を入れていないので、実装の側で呼び出しを書き漏らすことはない。

- どの Task が、どのフラグで呼び、成功したか
- 呼ぶ前と後に、どの User、UTS、Network、Mount、IPC の Namespace に居て、子がどの PID Namespace に入るか
- 呼んだ後の、それまでに現れたすべての UTS Namespace の名前と、所有する User Namespace
- どの Task がどの Task を作ったか

記録の例を示す。`t0` や `uts1` は、現れた順に付けた番号である。PID や inode の番号ではない。

```
call t1 clone user,uts,net,pid,mount,ipc -> t2 | user0,uts0,net0,mount0,ipc0,pid0 -> user0,uts0,net0,mount0,ipc0,pid0 | uts0="host"@user0 uts1="host"@user1
call t2 sethostname "inside" -> ok | user1,uts1,net1,mount1,ipc1,pid1 -> user1,uts1,net1,mount1,ipc1,pid1 | uts0="host"@user0 uts1="inside"@user1
```

`runtime/observe.sh` は、次の実行を記録し、期待した記録と比べる。どの記録も、モデルとの照合に使う。

| 記録 | 実行 | 結果 |
| --- | --- | --- |
| `no-namespace` | User か UTS の Namespace の数を 0 に制限して、`create` する | `clone` が失敗し、名前を書く前に止まる |
| `other-writes` | lyrun ではないプログラムが、`/proc` 経由の書き込みと、同じ名前の書き込みをする | どちらも記録に残る |
| `refused-rename` | User Namespace だけを作ったプログラムが、名前を変えようとする | Linux が断る |
| `create-and-start` | lyrun の `create` と `start` が成功する | 名前は `uts1` にだけ書く |

### 照合の方法

照合に使う記録は `proof/linux/records/` に置いた。証明の検査と一緒に確かめるので、Linux が無くても動く。

1. `read.awk` が、記録の 1 行を、呼び出し 1 回分のデータに書き換える。
2. モデルの起動直後の状態 `booted` から始め、記録の順に `evaluate_syscall` を当てはめる。
3. 1 回ごとに、次の節の 2 つの主張を証明検査器が確かめる。
4. 次の呼び出しは、モデルが出した状態から続ける。

`runtime/observe.sh` は同じ実行を記録し直し、置いてある記録と同じことを確かめる。

### 確かめる主張

| 主張 | 内容 |
| --- | --- |
| `agrees` | 呼ぶ前に見えたもの、成否、呼んだ後に見えたものが、モデルと同じである |
| `spares_the_first` | 起動前からある UTS の名前を、変えようとしていない |

2 つに分けたのは、ホスト名を変えて元に戻す実行が、Linux の動作としては正しいためだ。`agrees` だけでは見つからない。

誤った記録を 19 個作り、どれも狙った所で拒否されることを `proof/linux/records/check.sh` で確かめている。

- 分離の前にホスト名を変え、元に戻す。または、同じ名前を書く
- 子の名前がホストに届く。子が UTS や Network を共有する。作成側も移動する
- 新しい UTS を、ホストの User Namespace が所有する
- Linux とモデルで、成否が違う
- モデルに無い syscall やフラグがある。記録が途中で切れている

### 照合で分かった違い

- User Namespace の数の上限に当たると、Linux は `ENOSPC` を返す。モデルは `EPERM` を返す。そのため、エラーの番号は比べず、成否だけを比べる。
- 65 バイト以上の名前を、Linux は `EINVAL` で断る。モデルには、名前の長さが無い。この失敗は照合の対象にしていない。

### 照合が頼っていること

- `observe.c` が見たとおりに書き、`read.awk` が記録のとおりに書き換える。
- 記録を始めたプロセスは、最初の User Namespace の root で、すべての capability を持つ。記録には capability が無い。
- User Namespace を作る呼び出しが失敗したとき、その理由はモデルの外にあったとみなす。この失敗は、状態が変わらないことだけを確かめている。

記録から直接は分からないことが 3 つある。

- 書き込み先の UTS Namespace は、呼んだときの所属から推定している。Linux の `sethostname` は、呼んだ Task の UTS Namespace に書くためだ
- 上に挙げた以外の syscall は、記録の最後の行に番号と回数だけを残す。`capset` や `mount` もここに入る
- 記録したのは、Apple silicon の上で Rosetta を通した実行と、CI の x86-64 の Linux での実行だけである。どちらも同じ記録になった
