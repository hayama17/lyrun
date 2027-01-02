'use strict';
const {files, entries, guides, rev, proofs} = JSON.parse(document.querySelector('#snapshot').textContent);
const $ = s => document.querySelector(s);
const esc = str => String(str).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const base = 'https://github.com/hayama17/lyrun';
const dialog = $('#dialog');
const types = {
  server:'M4 3h16v7H4z M4 14h16v7H4z M7 6.5h.5 M7 17.5h.5',
  play:'M6 4v16l14-8z', shield:'M12 2l8 3v6q0 7-8 11-8-4-8-11V5z M8.5 12l2.5 2.5 4.5-5',
  list:'M5 3h14v18H5z M9 8h6 M9 12h6 M9 16h3', search:'M17 17l5 5 M18 10a8 8 0 1 1-16 0 8 8 0 1 1 16 0',
  book:'M12 6Q8 3 2 5v14q6-2 10 1 4-3 10-1V5q-6-2-10 1v14',
  code:'M7 6l-6 6 6 6m10-12 6 6-6 6M14 3l-4 18',
  git:'M6 7v10m0-10a2.5 2.5 0 1 0 0-5 2.5 2.5 0 1 0 0 5M6 22a2.5 2.5 0 1 0 0-5 2.5 2.5 0 1 0 0 5M18 9a2.5 2.5 0 1 0 0-5 2.5 2.5 0 1 0 0 5M18 9q0 6-5 6t-5 3',
  check:'M4 12l5 5L20 6', right:'M9 5l7 7-7 7', arrow:'M3 12h17m-7-7 7 7-7 7',
  close:'M5 5l14 14M5 19L19 5', open:'M13 4h7v7m0-7L9 15M9 5H4v15h15v-5',
  info:'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 11v6M12 7v.3',
  folder:'M3 5h7l2 2h9v12H3z', back:'M21 12H4m7 7-7-7 7-7', menu:'M3 6h18M3 12h18M3 18h18',
  net:'M9 3h6v5H9zM3 16h6v5H3zm12 0h6v5h-6zM12 8v4m-6 4v-4h12v4',
  layers:'M2 7l10-5 10 5-10 5zM2 12l10 5 10-5M2 17l10 5 10-5',
};
function icon(name, size=18) {
  return `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linejoin="round" stroke-linecap="round"><path d="${types[name]}"/></svg>`;
}
const logo = `<svg width="36" height="38" viewBox="0 0 36 38" aria-hidden="true"><path fill="#058f80" d="M18 1 34 10 18 19 2 10Z"/><path fill="#21c6ae" d="M2 14 16 22 16 37 2 29Z"/><path fill="#065952" d="M34 14 20 22 20 37 34 29Z"/></svg>`;
const keys = Object.keys(entries);
const incoming = Object.fromEntries(keys.map(k=>[k,[]]));
for (const [key, entry] of Object.entries(entries)) {
  for (const ref of entry.refs) incoming[ref].push(key);
}
const descriptions = {};
for (const guide of guides) {
  for (const s of guide.steps) descriptions[s.links[0]] ??= s.title;
  descriptions[guide.bridge.key] = guide.question;
}
const codeLink = key => `<button class="symbol" data-ref="${key}" title="${entries[key].path}">${icon('code',15)}${entries[key].name}${icon('right',13)}</button>`;
const gitLink = rev ? `<a class="git" target="_blank" rel="noreferrer" href="${base}/commit/${rev}">${icon('git',16)}${rev.slice(0,8)} ${icon('open',14)}</a>` : 'ローカル版';
let topic, choice, step, mode, lastFocus, historyKeys = [];
let lastQuery = "", lastFilter = "";
const main = $('main');
function nav() {
  const route = location.hash.slice(1).split('/');
  leaveMap();
  document.body.classList.toggle('mapping', !route[0] || route[0]==='map');
  if(document.body.classList.contains('mapping')) {
    openMap(route[1]);
    return;
  }
  topic = guides.find(t => t.id === route[0]) || guides[0];
  mode = ['library','about'].includes(route[0]) ? route[0] : 'guide';
  choice = 0;
  step = 0;
  $('#side').innerHTML = `<a class="brand" href="#map">${logo}<div><b>lyrun</b><small>Proof Explorer</small></div></a>
    <nav><a href="#map">${icon("net")}証明ツリー</a><h4>具体例から読む</h4>${guides.map(t => `<a href="#${t.id}" class="${mode==='guide' && t===topic?'active':''}">${icon(t.icon)}${t.title}</a>`).join('')}
    <h4>調べる</h4><a href="#library" class="${mode==='library'?'active':''}">${icon('code')}定義を探す <small>${keys.length.toLocaleString()}</small></a>
    <a href="#about" class="${mode==='about'?'active':''}">${icon('book')}読み方と用語</a></nav>
    <div class="foot"><div>${icon('git')}hayama17 / lyrun</div><span>${Object.keys(files).length} files · Lyren</span></div>`;
  const title = mode==='guide'?topic.title:mode==='library'?'定義を探す':'読み方と用語';
  document.title = title+' · lyrun';
  $('#bar').innerHTML = `<button id="menu" aria-label="メニュー">${icon('menu')}</button><span class="crumb">${mode==='guide'?'具体例から読む':'調べる'}${icon('right',13)}</span><b>${title}</b>
    <button id="search" aria-label="定義を検索">${icon('search',16)}<span>定義を検索</span><kbd>/</kbd></button>${gitLink}`;
  if(mode==='library') library(main);
  else if(mode==='about') about();
  else guidePage();
  window.scrollTo(0,0);
}
function guidePage() {
  const b = topic.bridge;
  main.innerHTML = `<h1>${topic.question}</h1><p class="intro">${topic.intro}</p>
    <section class="demo" aria-label="説明用の例">
      <div class="demoHead"><strong>${icon('layers',17)}具体例</strong><div id="options"></div></div>
      <div id="scene" aria-live="polite"></div>
    </section>
    <section class="bridge">
      <div class="gap"><span class="tag">見落とし</span><h3>${b.hole}</h3><p>${b.gap}</p></div>
      <div class="join">${icon('arrow',20)}</div>
      <div class="claim"><span class="tag">モデル上の命題</span><h3>${b.claim}</h3>${codeLink(b.key)}</div>
    </section>
    <div class="sectionHead"><h2>証明をたどる</h2><a href="#about">${icon('book',15)}用語を確認</a></div>
    <section class="walk"><div id="steps"></div><article id="explain"></article></section>
    <section class="limits"><h3>${icon('info')}どこまで言える？</h3><p><b>前提</b>　${b.pre}</p><p>${b.note}</p><p>${topic.limit}</p>
    <h3>実機について信頼すること</h3><p>${topic.trust}</p>
    <div class="links">${b.links.map(codeLink).join('')}</div></section>
    <footer>具体例は説明用の図です。定理と証明は Lyren のソースで確認できます。 <a href="#about">検査方法 ${icon('open',13)}</a></footer>`;
  const options = {
    hostname:['子だけ変更','親と共有','途中で戻す'],
    start:['A が先','B が先','取得後に停止'],
    execve:['上限内','上限を超過','設定なし']
  }[topic.id];
  $('#options').innerHTML = options.map((label,i)=>`<button data-case="${i}">${label}</button>`).join('');
  $('#steps').innerHTML = topic.steps.map((s,i)=>`<button data-step="${i}"><i>${i+1}</i><span>${s.q}</span>${icon('right',15)}</button>`).join('');
  scene();
  explain();
}
function explain() {
  const s = topic.steps[step];
  for(const b of document.querySelectorAll('[data-step]')) b.setAttribute('aria-pressed',+b.dataset.step===step);
  $('#explain').innerHTML = `<small>STEP ${String(step+1).padStart(2,'0')} / 0${topic.steps.length}</small>
    <h3>${s.title}</h3><p>${s.body}</p><p>${s.why}</p>
    <h5>関連する定義と証明</h5><div class="links">${s.links.map(codeLink).join('')}</div>
    <div class="paging"><button data-step="${step-1}" ${!step?'disabled':''}>${icon('back',16)} 前へ</button>
    <button data-step="${step+1}" ${step===topic.steps.length-1?'disabled':''}>次へ ${icon('arrow',16)}</button></div>`;
}

// The scenarios are illustrations, not evaluations of Lyren or syscalls.
function machine(child) {
  const front=child?'#94e4ce':'#bacaf9', side=child?'#44b8a2':'#849bed';
  const ink=child?'#10695e':'#354f9c', top=child?'#def9ed':'#eef2ff';
  return `<svg class="machine" viewBox="0 0 128 114" aria-hidden="true">
   <path fill="${side}" opacity=".2" d="M63 112 2 82 63 51 125 82Z"/>
   <g fill="none" stroke="${ink}" stroke-width="1.65" stroke-linejoin="round" stroke-linecap="round">
   <path fill="white" d="M64 49 120 77v6l-56 27L8 83v-6Z"/><path fill="${top}" d="M64 49 120 77 64 104 8 77Z"/>
   ${child?`<path fill="${front}" d="M22 29 64 50v46L22 75Z"/><path fill="${side}" d="M106 29 64 50v46l42-21Z"/>
     <path fill="${top}" d="M22 29 64 8l42 21-42 21Z"/><path stroke-width="3" stroke="white" d="M30 41v30m8-26v30m8-26v30m8-26v30"/>
     <path d="M30 41v30m8-26v30m8-26v30m8-26v30M85 40v45M71 54v30m28-44v30"/>
     <path stroke="white" stroke-width="3" d="M76 59v15m17-24v15"/><path d="M38 28l26-13 26 13m-17 9L48 24m33 9L56 20" opacity=".48"/>`:
    [38,19,0].map(y=>`<g transform="translate(0 ${y})"><path fill="${front}" d="M21 25 64 46v14L21 39Z"/><path fill="${side}" d="M107 25 64 46v14l43-21Z"/>
    <path fill="${top}" d="M21 25 64 4l43 21-43 21Z"/><path stroke-width="3" d="M29 36l14 7M75 48l22-11"/>
    <circle fill="white" cx="55" cy="49" r="2.3"/></g>`).join('')}
   </g></svg>`;
}
function host(child,title,name,subtitle) {
  return `<div class="host">${machine(child)}<div><small>${title}</small><b>${name}</b><code>${subtitle}</code></div></div>`;
}
function timeline(labels, values) {
  return `<div class="timeline">${values.map((v,i)=>`<div><small>${labels[i]}</small><strong>${v}</strong></div>`).join(`<span>${icon('arrow',23)}</span>`)}</div>`;
}
function scene() {
  for(const b of document.querySelectorAll('[data-case]')) b.setAttribute('aria-pressed',+b.dataset.case===choice);
  let art, message, status, ok=choice===0;
  if(topic.id==='hostname'){
    const shared = choice===1;
    art=choice===2 ? timeline(['親の名前・最初','子が誤って変更','元に戻す'],['host','web','host']) :
      host(false,'親プロセス','host','UTS 01') +
      `<div class="edge"><span>${shared?'同じ保存先':'別の保存先'}</span><div></div></div>` +
      host(true,'子プロセス',shared?'host':'web',shared?'UTS 01':'UTS 02');
    status=['親はそのまま','変更を拒否','仮の反例'][choice];
    message=['子専用の UTS に web と書き込みました。親の UTS には host が残ります。',
      '親の UTS を共有すると親の名前まで変わり得ます。lyrun は書き込む前に止めます。',
      '誤った手順を仮定した例です。最初と最後は同じでも、途中で親の名前が変わっています。'][choice];
  } else if(topic.id==='start'){
    ok=choice!==2;
    art=timeline(['起動許可','先に取得','子の起動'],['1 枚',choice===1?'start B':'start A', ok?'1 回':'0 回']);
    status=ok?'一度だけ':'起動できない';
    message=ok?'もう一方は許可を取得できません。子が受け取った許可は実行すると使用済みになります。':'A が許可を取った直後に停止。B は許可を取れず、子にも届きません。';
  } else {
    art=timeline(['no_new_privs','実行前の permitted','実行後の保証'],[choice===2?'OFF':'ON',choice===1?'SETUID':'なし',ok?'上限内':'判定外']);
    status=ok?'条件成立':'前提が不足';
    message=['上限を空に設定。モデル上、実行後も permitted と effective は空です。','上限は空ですが、すでに SETUID を持っています。この定理は使えません。','権限の上限は空でも、no_new_privs が無効なので結論は出せません。'][choice];
  }
  $('#scene').innerHTML=`<div class="art">${art}</div><div class="result ${ok?'':'warn'}"><b>${icon(ok?'check':'info',16)}${status}</b>${message}</div>`;
}

const dictionary = [
  ['Task','Linux が実行の単位として扱うものです。モデルは Task の識別子と、見る場所によって変わる PID を分けて考えます。','model.objects.task_object'],
  ['UTS Namespace','ホスト名を持つ場所です。二つの Task が同じ場所を参照していれば、一方が変えた名前をもう一方も見ます。','model.objects.namespace'],
  ['User Namespace','ユーザーや権限を扱う範囲です。親子関係があり、UTS などの Namespace を誰が所有するかにも関わります。','model.objects.user_namespace'],
  ['LinuxState','ある時点に存在する Task や Namespace などを、識別子から引けるようにまとめたモデルの状態です。','model.state.linux_state'],
  ['到達可能性','ある状態からモデルで許された操作を 0 回以上重ねて、別の状態に行けることです。','model.history.reachable'],
  ['Capability','権限を機能ごとに分けたもの。現在のモデルは sys_admin、sys_ptrace、setuid、setfcap、setpcap を扱います。','model.objects.capability'],
  ['execve','今の Task で別のプログラムを実行する操作です。実行後の権限を計算し直します。','model.syscalls.evaluate_execve']
];
function about(){
  main.innerHTML=`<h1>証明をどう読めばいい？</h1>
    <section class="notes"><h2>証明ツリーの見方</h2>
    <p>上が結論、下がその根拠です。枝の「＋」で一段開き、「−」で閉じます。カードを選ぶと、その証明を使う場所も探せます。</p>
    <p>実線は引数の位置を照合した合成候補です。破線は証明の本文に名前が出てくる関係で、すべてが独立に必要な前提とは限りません。黄色は呼び出し側から渡される値や仮定です。</p>
    <p>型に注釈があり本体が opaque または refl で始まる宣言を証明候補としています。全証明の一覧ではありません。日本語は主要な定理に付けた解説です。表示はソースの推定で、型検査は行いません。</p></section>
   <p class="intro">例で疑問を持ち、命題の前提と結論を読み、気になる部分だけソースへ進みます。</p>
   <section class="notes"><h2>何が証明なのか</h2>
     <p><b>具体例</b>　ここで切り替えるのは、仕組みを説明するための図です。Linux や Lyren を実行していません。一例が成功しても、全ケースの保証にはなりません。</p>
     <p><b>命題</b>　どの条件で何が成り立つかを述べたものです。Lyren の <code>∀</code> は「どの値についても」、<code>→</code> や <code>-></code> は命題の間では「左が成り立てば右が成り立つ」と読めます。</p>
     <p><b>証明</b>　命題に対応する型の値を組み立て、Lyren の検査器がその型に合うと確認します。たとえば次の定理では、隔離の条件と Task の一手を受け取り、親側の UTS が保たれることを導いています。</p>
     ${codeLink('runtime.decisions.lasting.it_spares_the_maker')}
     <p><b>信頼する部分</b>　モデルが Linux を十分に表すこと、実行器の観測や syscall が対応すること、検査器とコンパイラが正しく動くことは別に確かめる必要があります。</p>
     <h2>自分で検査するには</h2><p>このページはソースの読み取り専用です。対応する checkout で README に従って Lyren を用意し、次のコマンドを実行してください。</p>
     <pre>LYR=/absolute/path/to/lyr bash proof/linux/check.sh</pre>
     <p>日本語の解説と読む順番は手書きです。参照候補は名前を照合した結果で、機械検証された依存グラフではありません。</p>
     <a class="symbol" target="_blank" rel="noreferrer" href="${base}/blob/${rev||'main'}/README.md">README ${icon('open',15)}</a></section>
     <h2>用語</h2>${dictionary.map(([word,body,key])=>`<section class="notes"><h3>${word}</h3><p>${body}</p>${codeLink(key)}</section>`).join('')}`;
}
function showDialog(html,wide=false) {
  if(!dialog.open) lastFocus=document.activeElement;
  dialog.className=wide?'wide':'';
  dialog.innerHTML=html;
  if(!dialog.open) dialog.showModal();
  dialog.scrollTop=0;
  dialog.querySelector('input,button')?.focus();
}
function modalBar(title){
  return `<div class="modalBar"><h2 id="modalTitle">${esc(title)}</h2><button aria-label="閉じる" data-close>${icon('close')}</button></div>`;
}
function row(k) {
  const e=entries[k];
  return `<button class="row" data-ref="${k}"><span>${icon(e.path.startsWith('runtime/')?'code':'net',16)}</span>
    <div><strong>${e.name}</strong>${descriptions[k]?`<em>${descriptions[k]}</em>`:''}
    <small>${e.path} · L${e.line}</small></div>${icon('right',15)}</button>`;
}
function library(root){
  const modal=root===dialog;
  const html=`${modal?modalBar('定義を検索'):'<h1>定義を探す</h1><p class="intro">定義名、ファイル名、解説の見出しで検索できます。</p>'}
    <div class="finder">${icon('search')}<input type="search" aria-label="定義を検索" placeholder="例  may_rename、execve、ホスト名" autocomplete="off">
    <select aria-label="対象を絞り込む"><option value="">すべて</option><option value="proof/linux/runtime/">Runtime Model</option>
    <option value="proof/linux/model/">Linux Model</option><option value="proof/linux/theorems/">Theorems</option>
    <option value="runtime/">実行コード</option></select></div>
    <div class="hits"></div><div class="rows"></div>`;
  if(modal) showDialog(html);
  else root.innerHTML=html;
  const input=root.querySelector('input'),filter=root.querySelector('select'), rows=root.querySelector('.rows');
  function search(){
    if(modal){lastQuery=input.value; lastFilter=filter.value}
    const q=input.value.trim().toLowerCase();
    const score=k=>entries[k].name===q?0:entries[k].name.startsWith(q)&&q?1:descriptions[k]?2:3;
    const found=keys.filter(k=>entries[k].path.startsWith(filter.value) &&
      (k+' '+entries[k].path+' '+(descriptions[k]||'')).toLowerCase().includes(q)).sort((a,b)=>score(a)-score(b));
    root.querySelector('.hits').textContent=found.length.toLocaleString()+' 件の定義';
    let n=0;
    function more(){
      rows.querySelector('.more')?.remove();
      rows.insertAdjacentHTML('beforeend',found.slice(n,n+60).map(row).join(''));
      n+=60;
      if(n<found.length){
        rows.insertAdjacentHTML('beforeend','<button class="more">さらに表示</button>');
        rows.querySelector('.more').onclick=more;
      }
    }
    rows.innerHTML=found.length?'':'<p>一致する定義がありません。検索語や対象を変えてみてください。</p>';
    more();
  }
  input.oninput=filter.onchange=search;
  input.onkeydown=e=>{if(e.key==='Enter')rows.querySelector('.row')?.click()};
  if(modal){input.value=lastQuery;filter.value=lastFilter;input.focus();input.select()}
  search();
}
function highlight(line) {
  return esc(line).replace(/(\/\/.*)|\b(let|type|opaque|pub|true|false|refl|elim|match|with|foreign|fail)\b|(∀|:=|-&gt;)/g,
    (m,a,b)=>`<span class="${a?'comment':b?'keyword':'op'}">${m}</span>`);
}
function reading(k) {
  const guide=guides.find(g=>g.bridge.key===k);
  if(!guide) return descriptions[k] ? `<h3>${descriptions[k]}</h3>` : '';
  const b=guide.bridge;
  return `<section class="reading"><h3>${guide.question}</h3>
    <p><b>前提</b>　${b.pre}</p>
    <p><b>結論</b>　${b.claim}</p>
    <p><b>注意</b>　${b.note}</p>
    <div class="links">${b.links.map(codeLink).join('')}</div></section>`;
}
function source(k) {
  const e=entries[k];
  const lines=files[e.path].split('\n').slice(e.line-1,e.end);
  const github=rev?`<a target="_blank" rel="noreferrer" href="${base}/blob/${rev}/${e.path}#L${e.line}-L${e.end}">GitHub ${icon('open',14)}</a>`:'';
  showDialog(`${modalBar(e.name)}
    <div class="srcHead"><button data-prev>${icon('back',16)} 戻る</button><code>${e.path} · L${e.line}–${e.end}</code>${github}</div>
    ${proofs[k]?`<button class="symbol treeJump" data-tree="${k}">${icon('net')}この証明を中心に表示</button>`:''}
    ${reading(k)}
    <pre class="source" tabindex="0">${lines.map((l,i)=>`<span class="line"><i>${i+e.line}</i>${highlight(l)}</span>`).join('\n')}</pre>
    <p class="hint">${icon('info',16)}名前から推定した参照候補です。同名の変数による誤検出や、コンストラクタなどの見落としがあります。</p>
    <div class="refs">${[e.refs,incoming[k]].map((list,i)=>`<div><h3>${i?'この定義を使う候補':'この定義が使う候補'} · ${list.length}</h3>
       ${list.length?list.map(row).join(''):'候補なし'}</div>`).join('')}</div>`,true);
}
function closeMenu(){document.body.classList.remove('showMenu')}
document.addEventListener('click',e=>{
  const b=e.target.closest('button,a');
  if(b?.id==='menu'){document.body.classList.toggle('showMenu');return}
  closeMenu();
  if(e.target===dialog){const r=dialog.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)dialog.close()}
  if(!b)return;
  if(b.dataset.tree){
    dialog.close();
    location.hash='map/'+b.dataset.tree;
    return;
  }
  if(b.id==='search'){historyKeys=['search'];library(dialog)}
  if(b.hasAttribute('data-close')) dialog.close();
  if(b.hasAttribute('data-case')){choice=+b.dataset.case;scene()}
  if(b.hasAttribute('data-step')){
    const paging=b.closest('.paging');
    step=+b.dataset.step;
    explain();
    if(innerWidth<720||paging) $('#explain').scrollIntoView({block:'nearest'});
    if(paging) $('#explain button:not(:disabled)').focus({preventScroll:true});
  }
  if(b.dataset.ref){
    if(!dialog.open)historyKeys=[];
    historyKeys.push(b.dataset.ref);
    source(b.dataset.ref);
  }
  if(b.hasAttribute('data-prev')){
    historyKeys.pop();
    const last=historyKeys.at(-1);
    if(!last) dialog.close();
    else if(last==='search')library(dialog);
    else source(last);
  }
});
document.addEventListener('keydown',e=>{
  if(e.key==='Escape')closeMenu();
  if((e.key==='/'||((e.metaKey||e.ctrlKey)&&e.key==='k')) && !e.target.matches('input,select')){
    e.preventDefault();historyKeys=['search'];library(dialog);
  }
});
dialog.addEventListener('close',()=>{dialog.innerHTML='';lastFocus?.focus({preventScroll:true})});
window.addEventListener('hashchange',()=>{if(dialog.open)dialog.close();nav()});
