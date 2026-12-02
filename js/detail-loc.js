/* 119hyd-Map2 · js/detail-loc.js — 상세위치 (정보카드에서 보고 고치기) */
AppFiles.reg('js/detail-loc.js','v3.18.0'); // 파일 버전 표시 (tools/bump-version.py가 관리 — 손으로 고치지 않음)

/* ══════════ 상세위치 (v3.18.0) ══════════
   공문 서식 '상세위치(00인근)'에 적는 말. 가게 이름은 자주 바뀌어 현장에서 못 찾게 되므로,
   로드뷰·현장에서 보고 '오래가는 이름'(아파트·학교·빌딩명 또는 도로명 번호)으로 고칠 수 있게 한다.
   저장: 소화전 추가정보(extra)의 상세위치 칸 — 엑셀에 '상세위치…' 칸이 있었으면 그 칸 이름 그대로, 없으면 '상세위치'.
         mergeItemExtra로 이 키만 저장 (DB 함수가 일반 사용자에게 이 키를 허용하려면 sql/hydmap_v318.sql 필요)
   출력: 결과 엑셀 '상세위치' 칸 · 원본 형식 내려받기의 상세위치 칸 · 📜 이력 '상세위치 변경' */
const DETAIL_MAX=60;
let _detailEditIdx=-1; // 지금 고치는 중인 소화전(목록 순번), 없으면 -1

const _isDetailKey=k=>!String(k).startsWith('_')&&String(k).replace(/\s/g,'').startsWith('상세위치');
function detailKey(d){
  const k=d&&d.extra?Object.keys(d.extra).find(_isDetailKey):null;
  return k||'상세위치';
}
function detailText(d){
  const v=d&&d.extra?d.extra[detailKey(d)]:'';
  return v==null?'':String(v).trim();
}
// 바뀌기 쉬운 가게 이름인지 (안내만, 저장은 막지 않음)
const _DETAIL_SHOP=/치킨|호프|부동산|공인중개|슈퍼|마트|편의점|CU|GS25|세븐일레븐|이마트24|약국|식당|칼국수|감자탕|추어탕|국수|분식|김밥|모텔|여관|학원|미용|헤어|머리|정육|축산|세탁|문구|카페|커피|노래|PC방|당구|철물|족발|보쌈|갈비|횟집|포차|주점|안경|꽃집|카센터|공업사|자동차서비스|세차|휴대폰|핸드폰|통신|네일|피부|숍|샵|댁$/i;
function detailLooksShop(s){return _DETAIL_SHOP.test(String(s||''));}
// 자동 제안: ① 도로명주소 뒤의 건물명 + 인근  ② 도로명 번호 + 인근 (바뀌지 않는 기준)
function detailSuggestions(d){
  const a=String(d?.address||'').replace(/\s+/g,' ').trim();
  const out=[];
  const m=a.match(/^(?:서울(?:특별시)?\s+)?(?:\S+구\s+)?(\S+(?:로|길))\s+(\d+(?:-\d+)?)\s*(.*)$/);
  if(m){
    const bn=(m[3]||'').replace(/\(?주\)|㈜|\(주식회사\)|주식회사/g,' ').replace(/[()]/g,' ').replace(/\s+/g,' ').trim(); // (주)·㈜ 같은 회사 표시는 뺌
    const weakBn=!bn||bn.length<3||/^[가-하A-Z0-9]+동$/.test(bn)||/경비실|수위실|펌[프푸]실|^공장$/.test(bn)||detailLooksShop(bn);
    if(!weakBn)out.push(`${bn} 인근`);
    out.push(`${m[1]} ${m[2]} 인근`);
  }
  const cur=detailText(d);
  return [...new Set(out)].filter(s=>s!==cur);
}

// 정보카드 한 줄 (marker.js renderPopup에서 부름)
function detailRowHtml(idx,d){
  const cur=detailText(d);
  if(_detailEditIdx!==idx){
    return `<div class="iw-detail-row">
      <span class="iw-detail-lbl">📍 상세위치</span>
      <span class="iw-detail-val${cur?'':' empty'}">${cur?esc(cur):'(없음)'}</span>
      ${cur&&detailLooksShop(cur)?'<span class="iw-detail-warn" title="가게 이름은 바뀌기 쉬워요 — 아파트·학교·빌딩명이나 도로명 번호로 바꾸는 것을 권장">가게 이름</span>':''}
      <button class="iw-detail-edit" onclick="event.stopPropagation();detailEdit(${idx})" title="상세위치 고치기 (로드뷰·현장에서 보고)">✏️</button>
    </div>`;
  }
  const sug=detailSuggestions(d);
  return `<div class="iw-detail-row editing">
    <span class="iw-detail-lbl">📍 상세위치</span>
    <input id="detailInp-${idx}" class="iw-detail-inp" maxlength="${DETAIL_MAX}" value="${esc(cur)}" placeholder="예: 독산로 208 인근"
      oninput="detailWarnSync(${idx})" onkeydown="detailKeydown(event,${idx})">
    ${sug.length?`<div class="iw-detail-sug">${sug.map((s,k)=>`<button onclick="event.stopPropagation();detailUseSug(${idx},${k})">${esc(s)}</button>`).join('')}</div>`:''}
    <div class="iw-detail-warn2" id="detailWarn-${idx}" style="display:${detailLooksShop(cur)?'block':'none'}">⚠ 가게 이름은 바뀌기 쉬워요 — 위 제안처럼 바뀌지 않는 이름을 권장</div>
    <div class="iw-detail-btns">
      <button class="iw-detail-save" onclick="event.stopPropagation();detailSave(${idx})">저장</button>
      <button class="iw-detail-cancel" onclick="event.stopPropagation();detailCancel(${idx})">취소</button>
    </div>
  </div>`;
}
function detailEdit(idx){
  const prev=_detailEditIdx;_detailEditIdx=idx;
  if(prev>=0&&prev!==idx)hyReRender(prev);
  hyReRender(idx);
  setTimeout(()=>{const el=document.getElementById(`detailInp-${idx}`);if(el){el.focus();el.select();}},30);
}
function detailCancel(idx){_detailEditIdx=-1;hyReRender(idx);}
function detailUseSug(idx,k){
  const s=detailSuggestions(items[idx])[k];const el=document.getElementById(`detailInp-${idx}`);
  if(s&&el){el.value=s;detailWarnSync(idx);el.focus();}
}
function detailWarnSync(idx){
  const el=document.getElementById(`detailInp-${idx}`),w=document.getElementById(`detailWarn-${idx}`);
  if(el&&w)w.style.display=detailLooksShop(el.value)?'block':'none';
}
function detailKeydown(e,idx){
  e.stopPropagation(); // 전역 Esc(카드 닫기)·지도 단축키로 새지 않게
  if(e.key==='Enter'){e.preventDefault();detailSave(idx);}
  else if(e.key==='Escape'){e.preventDefault();detailCancel(idx);}
}
async function detailSave(idx){
  const d=items[idx];if(!d)return;
  const el=document.getElementById(`detailInp-${idx}`);
  const v=String(el?.value||'').replace(/\s+/g,' ').trim().slice(0,DETAIL_MAX);
  const from=detailText(d),key=detailKey(d);
  if(v===from){detailCancel(idx);return;}
  const btn=document.querySelector(`#detailInp-${idx}`)?.closest('.iw-detail-row')?.querySelector('.iw-detail-save');
  if(btn){btn.disabled=true;btn.textContent='저장 중…';}
  try{
    if(v)await mergeItemExtra(d,{[key]:v});
    else await mergeItemExtra(d,{},[key]);
  }catch(e){
    if(btn){btn.disabled=false;btn.textContent='저장';}
    const perm=e?.code==='42501'||/관리자만/.test(e?.message||'');
    showToast(perm?'상세위치 저장 권한이 아직 없습니다 — 관리자가 sql/hydmap_v318.sql을 실행해야 합니다':'상세위치 저장 실패: '+(e?.message||''),'err');
    return;
  }
  logHistory(d,'상세위치 변경',{from,to:v});
  _detailEditIdx=-1;
  showToast(v?`📍 상세위치: ${v}`:'상세위치를 지웠습니다','ok');
  hyReRender(idx);
}
