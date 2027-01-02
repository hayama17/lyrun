
// Only captions are authored here. Edges, argument positions and signatures
// are rebuilt from the checkout, including for declarations without captions.
const initialProof = 'runtime.linux.on_linux_call_by_call.lyrun_is_safe';
const captions = {
  'runtime.linux.on_linux_call_by_call.lyrun_is_safe':'UTS の隔離と二重起動の防止',
  'runtime.safe_call_by_call.tasks_are_safe':'各 syscall の時点でも起動手順の保証が成り立つ',
  'runtime.linux.small_steps.linux_is_small':'個々の syscall は許された遷移に収まる',
  'runtime.always_safe.always_safe':'4 条件から隔離・事前検査・起動回数の保証を導く',
  'runtime.linux.law_ordinary.linux_is_ordinary':'clone とホスト名変更はモデルの遷移に含まれる',
  'runtime.linux.law_confining.linux_confines':'子は隔離された状態で生まれ、その後も保たれる',
  'runtime.linux.law_looking_back.linux_looks_back':'検査で確かめた UTS の隔離はその後も続く',
  'runtime.linux.law_looking.linux_looks':'観測が示す隔離は後でも保たれる',
  'runtime.linux.on_linux_call_by_call.both_are_spared':'子のホスト名変更で親側の UTS は変わらない',
  'runtime.decisions.lasting.a_yes_gives_it':'検査を通ると親のいない範囲に隔離されている',
  'runtime.decisions.lasting.it_lasts':'UTS の隔離が後続の操作でも保たれる',
  'runtime.decisions.lasting.still_there':'存在した User Namespace は残る',
  'theorems.lasting.reachable_preserves_well_formed':'進んだ先でも状態の整合性は保たれる',
  'runtime.decisions.lasting.it_spares_the_maker':'親とその祖先が所有する UTS は変化しない',
  'runtime.linux.host.a_call_from_inside':'起動前からある Namespace を変えない',
  'theorems.isolation.the_outside_is_safe':'隔離範囲の外の Namespace は変わらない',
  'theorems.isolation.confinement_lasts':'隔離は到達可能な状態で保たれる',
  'runtime.container.runs_are_the_first':'run に進むときはまだ起動していない',
  'runtime.container.names_are_checked':'ホスト名を変更する本人が検査済み',
  'runtime.container.names_are_fine':'ホスト名の変更は指定した保護条件を満たす',
  'runtime.safe_call_by_call.safe_call_by_call':'命令の途中や失敗時にも保証が成立する',
  'runtime.proofs.calls_are_a_run.calls_are_a_run':'syscall の履歴を命令の履歴として読める',
  'runtime.linux.on_linux.checked_on_linux':'実行時の検査から UTS の隔離を導く',
  'runtime.linux.on_linux.safe_on_linux':'clone の条件から起動前の領域の保護を導く',
  'theorems.execve.a_program_stays_in_the_limit':'実行後も権限が上限に収まる',
  'theorems.execve.no_new_capability':'実行前の permitted を超えない',
  'runtime.linux.roots.new_since':'起動前になかった領域に入る',
  'runtime.linux.roots.root_lasts':'起動後に作った領域の隔離が続く',
  'runtime.linux.child_of_clone.child_of_clone':'clone が作った子の所属を示す'
};
const gloss = {
  all_verified:'各プロセスの命令列が検査に通る',
  call_history:'実行履歴がモデルの規則に従う',
  lyrun_runs:'実行履歴が lyrun の規則に従う',
  well_formed:'初期状態の参照に矛盾がない',
  tells_apart:'観測した識別子で同一性を正しく判定できる',
  has_entry:'必要な対象が存在する',
  looking:'検査の結果は正しく、保たれる',
  sparing:'隔離と検査の条件がそろえば名前を守れる',
  confining:'隔離が成立し、その後も保たれる',
  ordinary:'生成と名前変更が可能な遷移である',
  small:'個々の遷移が命令モデルの許す範囲にある',
  safe:'命令単位で安全性が成立する',
  reachable:'モデルの操作で到達できる',
  has_its_own_name:'親のいない範囲に隔離されている'
};
const proofKeys=Object.keys(proofs);
const usersOf=Object.fromEntries(proofKeys.map(k=>[k,[]]));
for(const k of proofKeys){
  for(const other of Object.keys(proofs[k].uses))usersOf[other].push(k);
  if(captions[k]) descriptions[k] ??= captions[k];
}
function summaryOf(k){
  const e=entries[k], p=proofs[k];
  return captions[k] || p.result;
}
function titleOf(n){
  return n.key ? summaryOf(n.key) : (gloss[n.need.split(' ')[0]]||n.need);
}
function requirements(k) {return proofs[k].slots.filter(s=>!s.param)}
function proofRoot(k) {return {key:k,kind:'goal',id:'root'}}
function childData(n) {
  if(!n.key || n.loop)return [];
  const proof=proofs[n.key];
  // Show the outer call and the arguments it receives at this particular use.
  if(!n.via && proof.application) {
    const call=proof.application;
    return [{key:call.rule,via:call,kind:'rule',at:n.key,line:call.line}];
  }
  if(n.via?.pairs.some(p=>p.via)){
    return n.via.pairs.map(pair=>{
      const need=proof.slots[pair.pos].need;
      return {key:pair.via?.rule,kind:pair.via?'evidence':'input',need,given:pair.given,
              via:pair.via,at:n.at,line:pair.via?.line};
    });
  }
  if(n.via && proof.application) {
    const app=proof.application;
    return [{key:app.rule,via:app,kind:'rule',at:n.key,line:app.line}];
  }
  return Object.entries(proof.uses).map(([k,line])=>({key:k,kind:'ref',at:n.key,line}));
}
const W=234,H=124,DX=259,DY=186;
// Merge subtree contours so that unused space below a short sibling is
// available to deeper branches. A shared lemma may occur under several paths.
function arrange(n){
  const lo=[0],hi=[0];
  for(const c of n.children){
    const band=arrange(c);
    let delta=0;
    band.lo.forEach((left,i)=>{
      if(hi[i+1]!==undefined)delta=Math.max(delta,hi[i+1]+DX-left);
    });
    c.shift=delta;
    band.lo.forEach((left,i)=>{
      lo[i+1]=Math.min(lo[i+1]??Infinity,delta+left);
      hi[i+1]=Math.max(hi[i+1]??-Infinity,delta+band.hi[i]);
    });
  }
  if(n.children.length){
    const center=n.children.at(-1).shift/2;
    for(const c of n.children)c.shift-=center;
    for(let i=1;i<lo.length;i++){lo[i]-=center;hi[i]-=center}
  }
  return {lo,hi};
}
const tags={goal:'主張',rule:'合成に使う定理',evidence:'根拠',input:'受け取る前提',ref:'本文の参照候補'};
function treeFor(rootKey,expanded) {
  const nodes=new Map();
  function build(n,path){
    n.loop=path.includes(n.key);
    const next=childData(n);
    n.size=next.length;
    n.open=!!n.size&&expanded.has(n.id);
    n.children=n.open?next.map((c,i)=>build({...c,id:n.id+'.'+i,parent:n},[...path,n.key])):[];
    return n;
  }
  const root=build(proofRoot(rootKey),[]);
  arrange(root);
  function position(n,x,y){
    n.x=x;n.y=y;
    nodes.set(n.id,n);
    for(const c of n.children)position(c,x+c.shift,y+DY);
  }
  position(root,0,0);
  return nodes;
}
let leaveMap=()=>{};
function openMap(key){
  if(!Object.hasOwn(proofs,key))key=initialProof;
  document.title=entries[key].name+' · lyrun';
  const expanded=new Set(['root','root.0']);
  if(key===initialProof && innerWidth>760){
    const slots=proofs[key].application?.pairs || [];
    const position=slots.findIndex(t=>t.via?.rule==='runtime.always_safe.always_safe');
    if(position>=0)expanded.add('root.0.'+position);
  }
  if(innerWidth<=760)expanded.delete('root.0');
  let nodes=treeFor(key,expanded),selected=null,frame=0,x=0,y=0,z=1;
  $('#side').innerHTML='';
  $('#bar').innerHTML=`<a class="mapBrand" href="#map">${logo}<b>lyrun</b></a><span class="brandTail">Proof Explorer</span>
    <button id="search" aria-label="定義を検索">${icon('search',17)}<span>証明・定義を検索</span><kbd>/</kbd></button>
    <a class="examples" href="#hostname">${icon('book')}具体例</a>
    <a href="#about" aria-label="読み方と用語">${icon('info',19)}</a>${gitLink}`;
  main.innerHTML=`<div id="workspace">
    <div id="plane" aria-label="証明ツリー。ドラッグで移動、ホイールで拡大縮小" tabindex="0">
      <div id="world"><svg id="wires" width="1" height="1" aria-hidden="true"></svg><div id="cards"></div></div>
    </div>
    <div id="rootBar"><div>${icon('net',19)}<select aria-label="中心にする証明" id="roots"></select></div>
      <button id="resetTree">初期表示</button></div>
    <div id="legend"><span>合成候補</span><span>参照候補</span><span>前提</span></div>
    <div id="camera"><button aria-label="縮小" id="out">−</button><button id="pct" title="等倍"></button><button aria-label="拡大" id="in">＋</button>
      <button id="fit" title="全体を表示" aria-label="全体を表示"><svg width="18" height="18" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.6"><path d="M2 7V2h5m6 0h5v5m0 6v5h-5m-6 0H2v-5"/></svg></button></div>
    <div id="tip">ドラッグで移動　·　スクロールで拡大縮小　·　＋ で枝を開く</div>
    <div id="inspector" hidden></div>
  </div>`;
  const plane=$('#plane'),world=$('#world'),inspector=$('#inspector'),select=$('#roots');
  const pinned=[initialProof,...proofKeys.filter(k=>k!==initialProof && captions[k])];
  for(const k of [...pinned,...proofKeys.filter(k=>!pinned.includes(k))]){
    const option=document.createElement('option');
    option.value=k; option.textContent=entries[k].name+(captions[k]?'':'  ·  '+entries[k].path);
    select.appendChild(option);
  }
  const themes=[
    [initialProof, '全体'],
    ['runtime.linux.on_linux_call_by_call.both_are_spared', 'UTS の隔離'],
    ['runtime.container.names_are_checked','事前検査'],
    ['runtime.container.runs_are_the_first','二重起動の防止']
  ];
  const topics=document.createElement('div');
  topics.id='themes';
  topics.innerHTML=themes.filter(([k])=>proofs[k]).map(([k,label])=>
    `<a href="#map/${k}" class="${key===k?'here':''}">${label}</a>`).join('');
  $('#workspace').append(topics);
  select.value=key;
  select.onchange=()=>location.hash='map/'+select.value;
  const room=()=>plane.clientWidth - (!inspector.hidden && innerWidth>760?inspector.offsetWidth:0);
  function fit(){
    const all=[...nodes.values()];
    const left=Math.min(...all.map(n=>n.x))-W/2, right=Math.max(...all.map(n=>n.x))+W/2;
    const height=Math.max(...all.map(n=>n.y))+H+20;
    const margin=innerWidth>840?90:133;
    z=Math.min(1.14,(room()-38)/(right-left),(plane.clientHeight-margin-83)/height);
    z=Math.max(.025,z);
    x=room()/2-(left+right)/2*z;
    y=Math.max(margin,(plane.clientHeight-height*z)/2);
    draw();
  }
  function card(n){
    const label=n.key?entries[n.key].name:n.given;
    const tag=n.need?n.need.split(' ')[0]:tags[n.kind];
    const dense=z<.52;
    return `<div class="node ${n.kind} ${selected===n.id?'picked':''} ${dense?'dense':''}" style="left:${n.x-W/2}px;top:${n.y}px">
      <button data-node="${n.id}" title="${esc(titleOf(n))}">
        <small>${icon(n.key?'net':'layers',14)}${esc(tag)}</small>
        <strong>${esc(titleOf(n))}</strong><code>${esc(label)}</code>
      </button>
      ${n.size?`<button class="fold" data-fold="${n.id}" aria-expanded="${n.open}" aria-label="${esc(label)} の枝を${n.open?'閉じる':'開く'}">${n.open?'−':'＋ '+n.size}</button>`:''}
    </div>`;
  }
  function draw() {
    if(frame)return;
    frame=requestAnimationFrame(()=>{
      frame=0;
      const width=plane.clientWidth,height=plane.clientHeight;
      const minX=-x/z-W,maxX=(width-x)/z+W,minY=-y/z-DY,maxY=(height-y)/z+DY;
      const cards=[],paths=[];
      for(const n of nodes.values()){
        if(n.y<minY||n.y>maxY)continue;
        if(n.x>=minX&&n.x<=maxX)cards.push(card(n));
        const parent=n.parent;
        if(!parent||Math.max(n.x,parent.x)<minX||Math.min(n.x,parent.x)>maxX)continue;
        const top=parent.y+H,mid=(top+n.y)/2;
        paths.push(`<path class="${n.kind}" d="M${parent.x} ${top} V${mid-8} Q${parent.x} ${mid} ${parent.x+Math.sign(n.x-parent.x)*8} ${mid} H${n.x-Math.sign(n.x-parent.x)*8} Q${n.x} ${mid} ${n.x} ${mid+8} V${n.y}"/>`);
      }
      const active=document.activeElement?.dataset?.fold;
      $('#cards').innerHTML=cards.join('');
      if(active)$('#cards').querySelector('[data-fold="'+active+'"]')?.focus({preventScroll:true});
      $('#wires').innerHTML=paths.join('');
      world.style.transform=`translate(${x}px,${y}px) scale(${z})`;
      plane.style.backgroundPosition=`${x}px ${y}px`;
      $('#pct').textContent=Math.round(z*100)+'%';
    });
  }

  function focus(n){
    z=Math.max(z,.89);
    x=room()/2-n.x*z;
    const h=plane.clientHeight-(innerWidth<=760&&!inspector.hidden?inspector.offsetHeight:0);
    y=Math.max(80,(h-H*z)/2)-n.y*z;
    draw();
  }
  function zoom(amt,cx=room()/2,cy=plane.clientHeight/2){
    const factor=Math.min(2.4,Math.max(.025,z*amt))/z;
    x=cx-(cx-x)*factor;y=cy-(cy-y)*factor;z*=factor;
    draw();
  }
  function hide(){
    inspector.hidden=true;selected=null;draw();
  }
  function jump(k){
    return `<button class="use" data-root="${k}"><strong>${esc(summaryOf(k))}</strong><code>${entries[k].name}</code></button>`;
  }
  function inspect(n){
    selected=n.id;
    const p=proofs[n.key],e=entries[n.key];
    const scope=n.key===initialProof?`<section class="scope"><h4>この定理で示す 3 つの性質</h4>
      <p>① UTS の隔離　子のホスト名変更は、起動前からある Namespace と、起動元の User Namespace およびその祖先が所有する UTS を変えません。</p>
      <p>② 事前検査　ホスト名を変更する本人について、検査で得た条件が成立します。</p>
      <p>③ 二重起動の防止　同じコンテナの run は高々 1 回です。</p>
      ${codeLink('runtime.safe_call_by_call.is_safe_now')}
      <p>モデルの前提のもとでの保証です。ファイルへのアクセスや通信全般の隔離はこの結論に含みません。</p></section>`:'';
    const combined=n.via?.pairs.filter(pair=>pair.via) || [];
    const inputs=combined.length?`<section><h4>この呼び出しで渡す証明</h4>${combined.map(pair=>
      `<div class="need">${esc(p.slots[pair.pos].need.split(' ')[0])}　${codeLink(pair.via.rule)}</div>`).join('')}</section>`:'';
    const use=n.at?`<div class="where">${n.kind==='ref'?'名前が出てくる証明':'この引数を渡す証明'}<br>${codeLink(n.at)} ${n.line?'L'+n.line:''}</div>`:'';
    const transfer=n.need?`<section><h4>この場所で必要な型</h4>
      <code>${esc(n.need)}</code><h4>実際に渡す式</h4><code>${esc(n.given)}</code>
      <p>呼び出し側の式と、定理の引数の型を位置で対応させています。型変数は置き換える前の表記です。</p></section>`:'';
    let more='';
    if(p){
      const uses=usersOf[n.key],args=requirements(n.key);
      more=`<section><h4>結論の型</h4><code>${esc(p.result)}</code>
        <h4>矢印の左側にある条件 · ${args.length}</h4>
        ${args.length?args.map(a=>`<div class="need">${gloss[a.need.split(' ')[0]]||''}<code>${esc(a.need)}</code></div>`).join(''):'名前のない引数はありません。'}
        <p>型の ∀ で束縛された引数はソースで確認できます。</p></section>
        <section><h4>この結果を使う証明の候補 · ${uses.length}</h4>${uses.map(jump).join('')||'この範囲に候補はありません。'}</section>`;
    }
    inspector.innerHTML=`<div class="closeRow"><span>${tags[n.kind]}</span><button id="unselect" aria-label="詳細を閉じる">${icon('close')}</button></div>
      <h2>${esc(titleOf(n))}</h2>
      ${e?codeLink(n.key):''}
      ${e&&key!==n.key?`<button class="centerHere" data-root="${n.key}">${icon('net',15)}この証明を中心にする</button>`:''}
      ${n.loop?'<p>同じ経路に再登場したため、ここで展開を止めました。</p>':''}
      ${n.kind==='ref'?'<p>本文の名前から推定した参照です。独立した前提であるとは限りません。</p>':''}
      ${scope}${inputs}${use}${transfer}${more}
      <p>ソースから抽出した候補です。Lyren の型検査結果を表示するものではありません。</p>`;
    inspector.hidden=false;inspector.scrollTop=0;
    $('#unselect').onclick=hide;
    inspector.querySelectorAll('[data-root]').forEach(b=>b.onclick=()=>location.hash='map/'+b.dataset.root);
    const screenX=x+n.x*z;
    if(screenX>room()-W*z/2-14||screenX<W*z/2+14||z<.58||innerWidth<=760)focus(n);
    else draw();
  }
  function toggle(id) {
    const before=nodes.get(id);
    if(before.open)expanded.delete(id);else expanded.add(id);
    nodes=treeFor(key,expanded);
    if(selected&&!nodes.has(selected))hide();
    const n=nodes.get(id);
    x+=(before.x-n.x)*z;
    if(n.open){
      const bottom=y+(n.y+DY+H)*z;
      if(bottom>plane.clientHeight-80)y-=bottom-plane.clientHeight+80;
      const start=x+n.children[0].x*z-W*z/2;
      const end=x+n.children.at(-1).x*z+W*z/2;
      if(start<15||end>room()-15)x+=room()/2-(start+end)/2;
    }
    draw();
  }
  const pointers=new Map();
  let drag=false,origin;
  plane.onpointerdown=e=>{
    if(e.button!==0)return;
    if(!pointers.size){origin=[e.clientX,e.clientY];drag=false}
    pointers.set(e.pointerId,[e.clientX,e.clientY]);
    if(e.target===plane)plane.setPointerCapture(e.pointerId);
    plane.classList.add('moving');
  };
  plane.onpointermove=e=>{
    const last=pointers.get(e.pointerId);
    if(!last)return;
    const pos=[e.clientX,e.clientY];
    if(Math.hypot(pos[0]-origin[0],pos[1]-origin[1])>4||pointers.size>1)drag=true;
    if(!drag)return;
    if(!plane.hasPointerCapture(e.pointerId))plane.setPointerCapture(e.pointerId);
    if(pointers.size===2){
      const anchor=[...pointers.entries()].find(([id])=>id!==e.pointerId)[1];
      const distance=v=>Math.hypot(v[0]-anchor[0],v[1]-anchor[1]);
      if(distance(last)>1)zoom(distance(pos)/distance(last),anchor[0],anchor[1]-plane.getBoundingClientRect().top);
    }else{x+=pos[0]-last[0];y+=pos[1]-last[1];draw()}
    pointers.set(e.pointerId,pos);
  };
  plane.onpointerup=plane.onpointercancel=plane.onlostpointercapture=e=>{
    if(e.type==="lostpointercapture" && e.target!==plane)return;
    pointers.delete(e.pointerId);
    if(!pointers.size)plane.classList.remove('moving');
  };
  plane.onclick=e=>{
    if(drag&&e.detail)return;
    const b=e.target.closest('button');
    if(b?.dataset.fold)toggle(b.dataset.fold);
    else if(b?.dataset.node)inspect(nodes.get(b.dataset.node));
    else hide();
  };
  plane.onwheel=e=>{
    e.preventDefault();
    zoom(Math.exp(-e.deltaY*(e.deltaMode===1 ? .035 : .00085)),e.clientX,e.clientY-plane.getBoundingClientRect().top);
  };
  plane.onkeydown=e=>{
    const move={ArrowLeft:[60,0],ArrowRight:[-60,0],ArrowUp:[0,60],ArrowDown:[0,-60]}[e.key];
    if(move){e.preventDefault();x+=move[0];y+=move[1];draw()}
    if(e.key==='+'||e.key==='=')zoom(1.25);
    if(e.key==='-')zoom(.8);
    if(e.key==='0')fit();
    if(e.key==='Escape')hide();
  };
  $('#in').onclick=()=>zoom(1.25);
  $('#out').onclick=()=>zoom(.8);
  $('#fit').onclick=fit;
  $('#pct').onclick=()=>zoom(1/z);
  $('#resetTree').onclick=()=>{leaveMap();openMap(key)};
  const onResize=()=>fit();
  window.addEventListener('resize',onResize);
  leaveMap=()=>{window.removeEventListener('resize',onResize);cancelAnimationFrame(frame)};
  fit();
}

