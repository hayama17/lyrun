# Linux の形式モデル

Linux のカーネルオブジェクトと、その参照関係、操作の意味を Lyren で形式化する。コンテナの隔離性は、その結果として導く。

モデルは [`proof/linux/`](../proof/linux/) にある。以前のモデル [`proof/uts/`](../proof/uts/) は、証明したい定理から逆算したもので、置き換えが終わるまで残してある。

## 今あるもの

| 層 | 状態 | ファイル |
| --- | --- | --- |
| 1. Kernel Objects | **できた** | `objects.lyr` |
| 2. LinuxState | **できた** | `state.lyr`、`well_formed.lyr`、`updates.lyr`、`example.lyr` |
| 3. Access Control | まだ | |
| 4. Operational Semantics | 設計だけ。下に書く | |
| 5. Runtime、6. Properties、7. Proofs | まだ | |

`table.lyr` は、ID からオブジェクトを引く表の部品である。`check.sh` は、全部を検査し、モデルを 1 行ずつ壊す試験も行う。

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

矢印は `state.lyr` の `refers` が持つ 8 種類の参照で、これ以外に参照は無い。`k` は `uts` か `network` である。
Task を指す矢印は無い。Task は、参照されて生きるのではなく、動いているから生きている。

## Linux との対応

リンクは Linux 6.12 のソースを指す。

### オブジェクト

| モデル | Linux | 残した情報 | ID を持つ理由 |
| --- | --- | --- | --- |
| `task_object` | [`task_struct`](https://github.com/torvalds/linux/blob/v6.12/include/linux/sched.h) | Credential、Namespace、fd table | 状態が書き換わる。操作の主体になる |
| `namespace uts` | [`uts_namespace`](https://github.com/torvalds/linux/blob/v6.12/include/linux/utsname.h) | 所有者、ホスト名 | 共有したまま名前が書き換わる |
| `namespace network` | [`net`](https://github.com/torvalds/linux/blob/v6.12/include/net/net_namespace.h) | 所有者 | 共有したまま中身が書き換わる |
| `user_namespace` | [`user_namespace`](https://github.com/torvalds/linux/blob/v6.12/include/linux/user_namespace.h) | 親、作ったユーザー、深さ | 権限の判定が、同じ実体かどうかを比べる |
| `file_table` | [`files_struct`](https://github.com/torvalds/linux/blob/v6.12/include/linux/fdtable.h) | fd ごとの参照と close-on-exec | `CLONE_FILES` で共有したまま書き換わる |
| `open_file` | [`file`](https://github.com/torvalds/linux/blob/v6.12/include/linux/fs.h) | 何を指すか、位置 | `dup` や `fork` の後も位置を共有する |

### 値

| モデル | Linux | 値にしてよい理由 |
| --- | --- | --- |
| `credential` | [`cred`](https://github.com/torvalds/linux/blob/v6.12/include/linux/cred.h) | Task の `cred` は書き換えず、新しいものに差し替える（[`commit_creds`](https://github.com/torvalds/linux/blob/v6.12/kernel/cred.c)）。共有しているかどうかは見えない |
| 無し | [`nsproxy`](https://github.com/torvalds/linux/blob/v6.12/include/linux/nsproxy.h) | 理由は同じ。Task が Namespace を直接指す形にした |
| `descriptor_entry` | fd table の中のポインタとビット | close-on-exec は、開いたファイルではなく fd に付く |
| `user_id` | `kuid_t` | カーネルから見たユーザーである。User Namespace の中で見える番号ではない |

### 捨てた情報

| 捨てたもの | 捨ててよい理由 | 必要になるとき |
| --- | --- | --- |
| 参照カウント | 参照からたどれるかどうか（`alive`）で導ける | 循環参照や解放漏れを扱うとき |
| ロック | syscall を 1 ステップで扱うと仮定した | 競合を扱うとき |
| Namespace の inode 番号 | カーネルの判定は、番号ではなく実体を比べる | `/proc/PID/ns` の番号で照合する検査を扱うとき。番号は再利用されうる |
| euid、suid、fsuid の区別 | まだ使わない。全部が同じと仮定する | setuid のプログラムを扱うとき |
| `CAP_SYS_ADMIN` と `CAP_SYS_PTRACE` 以外の capability | UTS と Network に入る判定では、この 2 つだけを使う予定 | Mount を足すとき。`CAP_SYS_CHROOT` も要る |
| bounding、ambient、inheritable | `execve` で権限が変わるときだけ効く | `execve` を足すとき。権限を「二度と取り戻せない」と言うには必ず要る |
| 開いたファイルの `f_cred` と flags | `setns` と sysctl への書き込みの判定は、開いた時ではなく使う時の Credential を見る | 開いた時の Credential を見るファイルを扱うとき。`/proc/PID/uid_map` が例 |
| UID の対応表 | 判定はカーネルから見たユーザーで行う | 対応の無いユーザーでの失敗を扱うとき |
| 親子関係（PPID） | 親が終わると付け替わるので、子孫の集まりは状態から分からない | 「コンテナの Task の集まり」は、操作の履歴から決める |
| スレッドグループ | 今の範囲に、スレッドを区別する操作が無い | User Namespace への `setns` を足すとき。複数スレッドだと断られる |
| ゾンビ | 終了した Task は fd table と Namespace をもう手放している。回収までをまとめて「消えた」とする。PID Namespace を足すまでは、これで足りる | 終了から回収までの間の、PID や User Namespace を扱うとき |
| fd table を持たない Task | カーネルスレッドなどに限られる | それらを扱うとき |
| Network Namespace の中身 | `setns` の判定に使わない | 通信の隔離を扱うとき |

## 寿命

オブジェクトは、参照されなくなっても表に残る。その代わり、`alive` が「動いている Task からたどれる」ことを表す。Linux が解放するのは、`alive` でないものである。

- ID は再利用されない。使われていない ID とは、表に何も無い ID のことだ
- `living_are_present`: `well_formed` な状態では、`alive` なオブジェクトは必ず存在する。解放後の参照が無いことに当たる

`alive` は、Linux でオブジェクトが残る条件より狭い。Linux では、bind mount や、送信中でまだ受け取られていない fd も、オブジェクトを生かす。
そのため「`alive` なら残っている」は言えるが、「`alive` でないから解放された」は、これらが無い場合に限る。

## well_formed

`well_formed` は、次の 3 つだけを言う。隔離については何も言わない。

1. どのオブジェクトの参照先も、存在する
2. 親の無い User Namespace は深さ 0 で、ほかは親より 1 深い。そのため、親をたどると必ず終わる
3. 親の無い User Namespace は 1 つしかない。Linux の [`init_user_ns`](https://github.com/torvalds/linux/blob/v6.12/kernel/user.c) に当たる

「effective な権限は permitted に含まれる」は入れていない。Linux では常に成り立つが、参照の正しさとは別の話なので、値についての不変条件として次の段階で分けて扱う。

| 証明したこと | 名前 |
| --- | --- |
| `well_formed` な状態がある。空の状態と、起動直後の小さな Linux | `empty_is_well_formed`、`booted_is_well_formed` |
| `well_formed` でない状態も書ける。無いものを指す Task | `dangling_is_not_well_formed` |
| 全部を共有する 2 つの Task は、何も隔離されていないが `well_formed` である | `sharing_is_well_formed` |
| 参照のグラフと `well_formed` の定義は食い違わない | `follow` |

### 更新ごとの保存

状態を変える最小の更新は 6 つある。syscall は、次の段階でこれらを組み合わせて書く。更新そのものは、その Task に許されているかを問わない。

| 更新 | 使う場面 | `well_formed` が保たれる条件 |
| --- | --- | --- |
| `put_task` | `clone`、`setns`、`unshare`、権限を捨てる | 新しい値の参照先がすべてある |
| `remove_task` | 終了 | 無し |
| `put_namespace` | Namespace を作る、ホスト名を変える | 所有者がある |
| `add_user_namespace` | User Namespace を作る | ID がまだ使われておらず、深さが親と合う。親が無いなら、ほかに親の無いものが無い |
| `put_file_table` | fd を開く、閉じる、送る、表をコピーする | 指しているファイルがすべてある |
| `put_open_file` | ファイルを開く、読み進める | 指している先がある |

syscall ごとの保存は、まだ証明していない。syscall の定義が次の段階だからである。

### 共有、コピー、寿命の例

| 例 | 結果 | 名前 |
| --- | --- | --- |
| fd table を共有し、片方がファイルを開く | もう片方にも見える | `shared_table_shows_it` |
| fd table をコピーし、片方がファイルを開く | もう片方には見えない | `copied_table_does_not` |
| fd table をコピーし、片方が読み進める | もう片方の位置も進む | `copied_table_shares_position` |
| Namespace に居る最後の Task が終わる | Namespace は `alive` でなくなる | `namespace_ends_with_its_task` |
| その前に、ほかの Task が fd を開いていた | 誰も居なくても `alive` のまま | `descriptor_keeps_namespace` |

## 次の段階の設計

まだ実装していない。

### step の結果

```
step   : environment -> linux_state -> task_id -> syscall -> result
result = (after : linux_state, answer : 成功した値 | errno, effects : 副作用の列)
```

`after` は、成功か失敗かによらず必ずある。失敗しても状態が変わる syscall があるためだ。[`close`](https://man7.org/linux/man-pages/man2/close.2.html) は、エラーを返しても fd を解放する。
「失敗したら状態は変わらない」は型に埋め込まず、成り立つ syscall ごとに定理として示す。

### 状態の差分に出ない副作用

同じ名前での上書きは、状態を比べても分からない。しかし Linux では観測できる。
`/proc/sys/kernel/hostname` を `poll` していると、同じ名前を書いたときにも通知が届く。実機（Linux 6.18.35 のコンテナ）で確かめた。

表し方を 3 つ比べた。

| 案 | 長所 | 短所 |
| --- | --- | --- |
| **`step` が副作用の列を返す** | 書き込みも読み取りも表せる。状態は小さいまま | 列が正しいことを、別に示す必要がある |
| オブジェクトに更新回数を持たせる | 状態の差分だけで分かる | Linux に無い欄が増える。読み取りは表せない |
| 操作と直前の状態から計算する | 定義が増えない | 意味論と別の場所に同じ規則を書くことになる |

1 つ目を勧める。副作用は「どのオブジェクトを読んだか、書いたか」と「何を通知したか」とする。
列の正しさは、「書いた」と列に無いオブジェクトは変わらない、という定理で示す。

### 非干渉性についての発見

ホスト名の通知は、UTS Namespace ごとに分かれていない。[`hostname_poll`](https://github.com/torvalds/linux/blob/v6.12/kernel/utsname_sysctl.c) が、カーネル全体で 1 つしかないためだ。
別の UTS Namespace で名前を変えると、ホスト側の `poll` にも通知が届く。これも実機で確かめた。

名前そのものは漏れない。しかし「コンテナの操作は、ホストから何も観測できない」という強い非干渉性は、Linux では成り立たない。
性質を定義するときは、「値が変わらない」と「何も観測できない」を分ける必要がある。

### Environment

状態から導けるものは、すべて Access Control で導く。Environment に置くのは、モデルに無い機能が決めることだけである。

| 判定 | 状態から導く部分 | Environment に置く部分 | 外せるとき |
| --- | --- | --- | --- |
| ほかの Task の `/proc/PID/ns` を開けるか | ユーザーと権限の比較 | その Task が `/proc` に見えるか。dumpable か | PID Namespace と Mount を足したとき |
| ホスト名の sysctl に書けるか | ユーザーが root か | `/proc/sys` が書き込める形で見えるか | Mount を足したとき |
| 新しい ID | 使われていないこと | どれが選ばれるか | 外さない。カーネルが選ぶ |
| 資源不足、LSM による拒否 | 無し | 起きるかどうか | 外さない |

Environment は、状態が変わると変わりうる。たとえば `/proc` を付け替えると、見える Task が変わる。そのため、次のようにする。

- `step` の引数として、**1 ステップごとに**渡す。`linux_state` の中には置かない
- ずっと変わらないとは仮定しない。定理に要る場合は、「どのステップでも、その時の状態に対してこう答える」という前提として書く

前のモデルは `may_open` を状態の中に置き、どの操作でも変わらないとしていた。これは、書かれていない仮定だった。

## モデル全体の仮定

- **syscall は原子的である。** 1 回の呼び出しを 1 ステップで扱う。実際には途中にほかの Task の操作が入る。`/proc/sys/kernel/hostname` への書き込みは、読み取りと書き戻しの間でロックを手放す、とソースのコメントにある
- ID は再利用されない
- カーネルにバグは無い
