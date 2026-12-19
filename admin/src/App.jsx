import { useEffect, useMemo, useRef, useState } from 'react';
import { onAuthStateChanged, sendEmailVerification, sendPasswordResetEmail, signInWithEmailAndPassword, signOut } from 'firebase/auth';
import { collection, collectionGroup, doc, getDoc, getDocs, limit, orderBy, query } from 'firebase/firestore';
import { Activity, CalendarDays, ChevronLeft, ExternalLink, LayoutDashboard, LogOut, Menu, RefreshCw, Scissors, Search, ShieldCheck, Store, Users, X, AlertCircle, Download, CreditCard, BarChart3, Eye, Clock3, Database, FileText } from 'lucide-react';
import { auth, db, configured } from './firebase';
import { performOwnerAction } from './adminService';
import { isValidAlgerianPhone } from './adminValidation.js';

const pages = [
 ['home','نظرة عامة',LayoutDashboard],['shops','المحلات',Store],['users','الحسابات',Users],
 ['reservations','الحجوزات',CalendarDays],['subscriptions','الاشتراكات',CreditCard],
 ['reports','التقارير',BarChart3],['audit','سجل العمليات',FileText],['updates','التحديثات',RefreshCw],['system','حالة النظام',Database],
];
const fmtDate = v => { if(!v)return '—'; const d=typeof v.toDate==='function'?v.toDate():new Date(v); return Number.isNaN(d.getTime())?'—':new Intl.DateTimeFormat('ar-DZ',{dateStyle:'medium',timeStyle:'short'}).format(d); };
const dateValue = v => { if(!v)return 0; const d=typeof v.toDate==='function'?v.toDate():new Date(v); return Number.isNaN(d.getTime())?0:d.getTime(); };
const label = s => ({open:'مفتوح',closed:'مغلق',break:'استراحة',waiting:'في الانتظار',called:'تم النداء',serving:'قيد الخدمة',completed:'مكتمل',cancelled:'ملغى',skipped:'لم يحضر',barber:'حلاق',customer:'زبون',active:'نشط',trial:'تجريبي',expired:'منتهٍ',suspended:'معلّق',deleted:'محذوف من المنصة',free:'مجاني',monthly:'شهري',yearly:'سنوي'}[s]||s||'—');
const display = v => v===null||v===undefined||v===''?'—':typeof v==='object'?(v.toDate?fmtDate(v):JSON.stringify(v)):String(v);
const csvCell = v => '"' + String(v??'').replaceAll('"','""') + '"';
function downloadCsv(name, headers, rows) {
 const csv='\uFEFF'+[headers.map(x=>csvCell(x)).join(','),...rows.map(row=>row.map(x=>csvCell(x)).join(','))].join('\r\n');
 const url=URL.createObjectURL(new Blob([csv],{type:'text/csv;charset=utf-8'}));
 const a=document.createElement('a'); a.href=url; a.download=name; a.click(); window.setTimeout(()=>URL.revokeObjectURL(url),1000);
}
function subscriptionOf(shop) {
 const raw=shop.subscriptionStatus||shop.subscription?.status||shop.planStatus||'غير محدد';
 const plan=shop.plan||shop.subscription?.plan||shop.subscriptionPlan||'—';
 const trialStartedAt=shop.trialStartedAt||null;
 const computedTrialEnd=trialStartedAt?new Date(dateValue(trialStartedAt)+14*24*60*60*1000):null;
 const end=shop.subscriptionEndsAt||shop.currentPeriodEnd||shop.trialEndsAt||shop.trialEnd||computedTrialEnd;
 const endMillis=end?dateValue(end):0;
 const expired=!['trial','active'].includes(raw)||(raw==='trial'&&(!endMillis||endMillis<=Date.now()))||(raw==='active'&&(!['monthly','yearly'].includes(plan)||!endMillis||endMillis<=Date.now()));
 return {status:expired?'expired':raw,plan,end,trial:raw==='trial'||!!(shop.trialStartedAt||shop.trialEndsAt||shop.trialEnd),shop};
}
export default function App(){
 const [user,setUser]=useState(null),[allowed,setAllowed]=useState(false),[checking,setChecking]=useState(true);
 const [email,setEmail]=useState(''),[password,setPassword]=useState(''),[error,setError]=useState(''),[busy,setBusy]=useState(false);
 const [resending,setResending]=useState(false),[resendMessage,setResendMessage]=useState(''),[resettingPassword,setResettingPassword]=useState(false),[resetMessage,setResetMessage]=useState('');
 const resendInProgress=useRef(false);
 const [page,setPage]=useState('home'),[mobile,setMobile]=useState(false),[loading,setLoading]=useState(false);
 const [data,setData]=useState({profiles:[],shops:[],reservations:[]}),[synced,setSynced]=useState(null),[detail,setDetail]=useState(null),[mutationBusy,setMutationBusy]=useState(false);
 const [auditLogs,setAuditLogs]=useState([]),[auditLoading,setAuditLoading]=useState(false);
 useEffect(()=>{
  if(!auth){setChecking(false);return;}
  return onAuthStateChanged(auth,async u=>{
   if(resendInProgress.current)return;
   setUser(u);setAllowed(false);
   if(!u){setChecking(false);return;}
   try{
    await u.reload();
    if(!u.emailVerified){setError('يجب تأكيد البريد الإلكتروني أولاً.');await signOut(auth);}
    else{
     await u.getIdToken(true);
     const a=await getDoc(doc(db,'admins',u.uid));
     if(a.data()?.role==='owner'){setAllowed(true);setError('');}
     else{setError('هذا الحساب غير مسجل كمالك في admins/{UID}.');await signOut(auth);}
    }
   }catch(e){
    const detail=e.code==='permission-denied'?'تحقق من قواعد Firestore ومن وجود سجل المالك role = owner.':e.message;
    setError('تعذر التحقق من الصلاحية: '+detail);await signOut(auth);
   }finally{setChecking(false);}
  });
 },[]);
 const resendVerification=async()=>{
  if(!email.trim()||!password){setError('أدخل البريد الإلكتروني وكلمة المرور أولاً.');return;}
  resendInProgress.current=true;setResending(true);setError('');setResendMessage('');
  try{const c=await signInWithEmailAndPassword(auth,email.trim(),password);await sendEmailVerification(c.user);await signOut(auth);setResendMessage('تم إرسال رسالة تأكيد جديدة. افحص البريد الوارد ومجلد Spam.');}
  catch(e){if(auth.currentUser){try{await signOut(auth);}catch{}}setError(e.code==='auth/too-many-requests'?'انتظر قليلاً ثم أعد المحاولة.':'تعذر إرسال رسالة التأكيد: '+e.message);}
  finally{resendInProgress.current=false;setResending(false);}
 };
 const resetPassword=async()=>{
  if(!email.trim()){setError('أدخل البريد الإلكتروني أولاً.');return;}
  setResettingPassword(true);setError('');setResetMessage('');
  try{await sendPasswordResetEmail(auth,email.trim());setResetMessage('إذا كان البريد مسجلاً، فسيصلك رابط إعادة التعيين.');}
  catch(e){setError('تعذر إرسال رابط إعادة التعيين: '+e.message);}finally{setResettingPassword(false);}
 };
 const refresh=async()=>{
  if(!allowed)return;setLoading(true);setError('');
  try{
   const [p,s,r]=await Promise.all([
    getDocs(query(collection(db,'profiles'),orderBy('createdAt','desc'),limit(1000))),
    getDocs(query(collection(db,'shops'),orderBy('createdAt','desc'),limit(500))),
    getDocs(query(collectionGroup(db,'reservations'),orderBy('createdAt','desc'),limit(500))),
   ]);
   setData({
    profiles:p.docs.map(x=>({id:x.id,...x.data()})),
    shops:s.docs.map(x=>{
     const shop={id:x.id,...x.data()};
     const count=Number(shop.ratingCount||0),total=Number(shop.ratingTotal||0);
     return {...shop,ratingAverage:count>0?(total/count).toFixed(1):'—',ratingCount:count};
    }),
    reservations:r.docs.map(x=>({id:x.id,shopId:x.ref.parent.parent?.id||'',...x.data()})),
   });setSynced(new Date());
  }catch(e){setError('تعذر تحميل البيانات: '+e.message);}
  finally{setLoading(false);}
 };
 useEffect(()=>{if(allowed)refresh();},[allowed]);
 const runAdminAction=async(name,payload)=>{
  if(!db||!user){setError('جلسة المالك أو قاعدة البيانات غير متاحة.');return;}
  setMutationBusy(true);setError('');
  try{
   await performOwnerAction({db,actorUid:user.uid,name,payload});
   await refresh();
   if(page==='audit')await refreshAuditLogs();
   setDetail(null);
  }catch(e){setError(e.message||'تعذر تنفيذ العملية الإدارية.');}
  finally{setMutationBusy(false);}
 };
 const refreshAuditLogs=async()=>{
  if(!db)return;
  setAuditLoading(true);setError('');
  try{
   const snapshot=await getDocs(query(collection(db,'adminAuditLogs'),orderBy('createdAt','desc'),limit(100)));
   setAuditLogs(snapshot.docs.map(x=>({id:x.id,...x.data()})));
  }catch(e){setError('تعذر تحميل سجل العمليات: '+(e.message||'خطأ غير معروف'));}
  finally{setAuditLoading(false);}
 };
 useEffect(()=>{if(allowed&&page==='audit')refreshAuditLogs();},[allowed,page]);
 const stats=useMemo(()=>({
  users:data.profiles.length,barbers:data.profiles.filter(x=>x.role==='barber').length,customers:data.profiles.filter(x=>x.role==='customer').length,
  shops:data.shops.length,open:data.shops.filter(x=>x.status==='open').length,
  active:data.reservations.filter(x=>['waiting','called','serving'].includes(x.status)).length,
  completed:data.reservations.filter(x=>x.status==='completed').length,
  cancelled:data.reservations.filter(x=>['cancelled','skipped'].includes(x.status)).length,
  suspended:data.profiles.filter(x=>x.platformStatus==='suspended').length,
 }),[data]);
 if(!configured)return <Setup/>;
 if(checking)return <div className="center">جارٍ التحقق من صلاحية الدخول…</div>;
 if(!user||!allowed)return <div className="login"><form onSubmit={async e=>{e.preventDefault();setBusy(true);setError('');setResendMessage('');try{await signInWithEmailAndPassword(auth,email.trim(),password);}catch(x){setError(x.code==='auth/invalid-credential'?'بيانات الدخول غير صحيحة.':x.message);}finally{setBusy(false);}}}>
  <div className="logo"><Scissors size={25}/> BARBERLY</div><small>بوابة المالك</small><h1>مرحباً بعودتك</h1><p>سجّل الدخول إلى لوحة إدارة المنصة.</p>
  <label>البريد الإلكتروني<input type="email" value={email} onChange={e=>setEmail(e.target.value)} required autoComplete="username"/></label>
  <label>كلمة المرور<input type="password" value={password} onChange={e=>setPassword(e.target.value)} required autoComplete="current-password"/></label>
  {error&&<div className="error"><AlertCircle size={16}/>{error}</div>}{resendMessage&&<div className="success-message">{resendMessage}</div>}{resetMessage&&<div className="success-message">{resetMessage}</div>}
  <button className="primary" disabled={busy}>{busy?'جارٍ الدخول…':'تسجيل الدخول'}</button>
  <button type="button" className="resend-button" disabled={resending||busy} onClick={resendVerification}>{resending?'جارٍ الإرسال…':'إرسال / إعادة إرسال رسالة تأكيد البريد'}</button>
  <button type="button" className="reset-button" disabled={resettingPassword||busy} onClick={resetPassword}>{resettingPassword?'جارٍ التجهيز…':'نسيت كلمة المرور؟'}</button>
  <div className="secure"><ShieldCheck size={16}/> دخول محمي للحسابات المصرّح بها</div>
 </form></div>;
 const current=pages.find(x=>x[0]===page);
 return <div className="shell">
  {mobile&&<button className="scrim" onClick={()=>setMobile(false)} aria-label="إغلاق"/>}
  <aside className={'side '+(mobile?'show':'')}><div className="brand"><div className="brand-icon"><Scissors/></div><div><b>BARBERLY</b><small>مركز إدارة المنصة</small></div><button className="close mobile" onClick={()=>setMobile(false)}><X/></button></div>
   <small className="section-label">إدارة ومراقبة المنصة</small>
   {pages.map(([id,name,Icon])=><button key={id} className={'nav '+(page===id?'selected':'')} onClick={()=>{setPage(id);setMobile(false);setDetail(null);}}><Icon size={18}/>{name}{page===id&&<ChevronLeft className="chev" size={16}/>}</button>)}
   <div className="side-bottom"><div className="secure"><ShieldCheck size={17}/><span>صلاحيات المالك فقط</span></div><button className="nav" onClick={()=>signOut(auth)}><LogOut size={18}/>تسجيل الخروج</button></div>
  </aside>
  <main><header><div className="heading"><button className="menu mobile" onClick={()=>setMobile(true)} aria-label="فتح القائمة"><Menu/></button><div><small>مساحة المالك</small><h2>{current?.[1]}</h2></div><span className="mode-pill">تحكم آمن</span></div><div className="head-actions"><small>{loading?'جارٍ مزامنة البيانات…':synced?'آخر مزامنة: '+fmtDate(synced):'بانتظار المزامنة'}</small><button className="icon-btn" aria-label="تحديث البيانات" title="تحديث البيانات" onClick={refresh} disabled={loading}><RefreshCw size={18}/></button><span className="avatar">{(user.email||'A')[0].toUpperCase()}</span></div></header>
   {error&&<div className="error banner"><AlertCircle size={17}/>{error}</div>}
   <section className="content">
    {page==='home'&&<><div className="intro"><div><small>ملخص المنصة</small><h1>لوحة قيادة BARBERLY</h1><p>مؤشرات تشغيلية مباشرة من بيانات المشروع، مع توضيح حدود السجلات المحمّلة.</p></div><span className="live">● متصل بقاعدة البيانات</span></div>
     <div className="stats">
      <Metric icon={Users} title="الحسابات" value={stats.users} note={stats.barbers+' حلاق · '+stats.customers+' زبون'}/>
      <Metric icon={Store} title="المحلات" value={stats.shops} note={stats.open+' مفتوح حالياً'}/>
      <Metric icon={Activity} title="الأدوار النشطة" value={stats.active} note="انتظار ونداء وخدمة"/>
      <Metric icon={CalendarDays} title="الحجوزات المحملة" value={stats.completed+stats.cancelled+stats.active} note={stats.completed+' مكتمل · '+stats.cancelled+' ملغى/غائب'}/>
      <Metric icon={ShieldCheck} title="الحسابات المعلقة" value={stats.suspended} note="تعليق داخل BARBERLY"/>
     </div>
     <div className="grid-two"><div className="panel"><div className="panel-head"><div><h3>توزيع الحسابات</h3><p>ضمن السجلات المحملة</p></div></div><Bar label="الحلاقون" value={stats.barbers} total={Math.max(stats.users,1)}/><Bar label="الزبائن" value={stats.customers} total={Math.max(stats.users,1)}/></div>
      <div className="panel"><div className="panel-head"><div><h3>حالة المحلات</h3><p>حالة التشغيل الحالية</p></div></div><Bar label="مفتوح" value={stats.open} total={Math.max(stats.shops,1)}/><Bar label="مغلق / استراحة" value={stats.shops-stats.open} total={Math.max(stats.shops,1)}/></div></div>
     <div className="panel"><div className="panel-head"><div><h3>أحدث الحجوزات</h3><p>آخر السجلات المتاحة من المحلات</p></div><button className="link" onClick={()=>setPage('reservations')}>عرض الكل ←</button></div><Reservations rows={data.reservations.slice(0,8)} shops={data.shops} onSelect={setDetail}/></div>
    </>}
    {page==='shops'&&<DataTable title="إدارة المحلات" subtitle="ملفات المحلات وبيانات المالك والحالة والتشغيل." rows={data.shops} columns={[['name','اسم المحل'],['city','المدينة'],['status','الحالة'],['ratingAverage','متوسط التقييم'],['ratingCount','عدد التقييمات'],['ownerId','معرّف المالك'],['createdAt','تاريخ الإنشاء']]} searchKeys={['name','city','ownerId','id']} onSelect={setDetail} exportName="barberly-shops.csv"
      quickAction={r=>runAdminAction(r.platformStatus==='deleted'?'adminRestoreShop':'adminArchiveShop',{shopId:r.id})}
      quickLabel={r=>r.platformStatus==='deleted'?'استعادة':'حذف'}
      quickConfirm={r=>r.platformStatus==='deleted'?'استعادة هذا المحل إلى المنصة؟':'حذف هذا المحل من المنصة مع الاحتفاظ بسجلاته؟'}/>}
    {page==='users'&&<DataTable title="إدارة الحسابات" subtitle="ملفات الحلاقين والزبائن والاتصال والارتباط بالمحل." rows={data.profiles} columns={[['displayName','الاسم'],['role','نوع الحساب'],['platformStatus','حالة المنصة'],['email','البريد الإلكتروني'],['phoneNumber','الهاتف'],['shopName','المحل المرتبط'],['createdAt','تاريخ التسجيل']]} searchKeys={['displayName','email','phoneNumber','uid','shopName']} onSelect={setDetail} exportName="barberly-accounts.csv"
      quickAction={r=>runAdminAction(r.platformStatus==='deleted'?'adminRestoreAccount':'adminDeleteAccount',{uid:r.uid||r.id})}
      quickLabel={r=>r.platformStatus==='deleted'?'استعادة':'حذف'}
      quickConfirm={r=>r.platformStatus==='deleted'?'استعادة هذا الحساب؟':'حذف هذا الحساب من خدمات BARBERLY مع الاحتفاظ بسجله؟'}/>}
    {page==='reservations'&&<><div className="page-title"><div><small>مركز المتابعة</small><h1>الحجوزات والطوابير</h1><p>بحث حسب الزبون أو المحل أو رقم الدور والحالة.</p></div><button className="export" onClick={()=>downloadCsv('barberly-reservations.csv',['رقم الدور','الزبون','الهاتف','المحل','الحالة','المصدر','وقت الحجز'],data.reservations.map(r=>[r.queueNumber,r.customerName,r.customerPhone,r.shopId,label(r.status),r.source,fmtDate(r.createdAt)]))}><Download size={16}/> تصدير CSV</button></div><Reservations rows={data.reservations} shops={data.shops} searchable onSelect={setDetail}/></>}
    {page==='subscriptions'&&<Subscriptions shops={data.shops} onSelect={setDetail}/>}
    {page==='reports'&&<Reports data={data} stats={stats}/>}
    {page==='audit'&&<AuditLogs rows={auditLogs} loading={auditLoading} onRefresh={refreshAuditLogs}/>}
    {page==='updates'&&<><div className="page-title"><div><small>قناة الإصدارات الرسمية</small><h1>تحديثات التطبيقات</h1><p>متابعة الإصدارات وملفات التحديث ومسار النشر المعتمد.</p></div></div><div className="update-cards"><a href="https://github.com/barberly-dev/BARBERLY-Updates/releases" target="_blank" rel="noreferrer"><Scissors/><b>تطبيق الحلاق</b><span>الإصدارات المنشورة <ExternalLink size={15}/></span><small>ملف القناة: barber.json</small></a><a href="https://github.com/barberly-dev/BARBERLY-Updates/releases" target="_blank" rel="noreferrer"><Users/><b>تطبيق الزبون</b><span>الإصدارات المنشورة <ExternalLink size={15}/></span><small>ملف القناة: customer.json</small></a><a href="https://github.com/barberly-dev/BARBERLY-Updates/actions" target="_blank" rel="noreferrer"><Activity/><b>مسار نشر التحديثات</b><span>متابعة GitHub Actions وتشغيل النشر المعتمد <ExternalLink size={15}/></span><small>لا يتم نشر APK تلقائياً من لوحة المالك</small></a></div><div className="note"><ShieldCheck/><p>يقرأ التطبيقان ملفات JSON من مستودع BARBERLY-Updates الرسمي، ويتحقق كل تطبيق من رقم البناء ورابط HTTPS وبصمة SHA-256 قبل فتح ملف التثبيت. نشر تحديث جديد يبقى عبر مسار GitHub Actions المعتمد.</p></div></>}
    {page==='system'&&<><div className="page-title"><div><small>المراقبة التقنية</small><h1>حالة النظام والاتصال</h1><p>معلومات الاتصال ومصدر البيانات وآخر مزامنة.</p></div></div><div className="system-grid"><Info icon={ShieldCheck} title="مصادقة المالك" value="متحقق" note="البريد مؤكد وسجل admins/{UID} يحمل role = owner"/><Info icon={Database} title="قاعدة البيانات" value="Firestore" note="المشروع الحالي barberly-1f089 · europe-west1"/><Info icon={Clock3} title="آخر مزامنة" value={synced?fmtDate(synced):'لم تتم'} note="المزامنة يدوية عبر زر التحديث"/><Info icon={FileText} title="حدود القراءة" value="1000 / 500 / 500" note="حسابات / محلات / حجوزات في كل مزامنة"/></div><div className="note"><ShieldCheck/><p>تُنفّذ العمليات المحددة عبر معاملات Firestore وقواعد تحقق خاصة بالمالك، مع سجل تدقيق لا يقبل التعديل أو الحذف. لا يلزم تشغيل Cloud Functions لهذه العمليات.</p></div></>}
    <footer>BARBERLY · لوحة الإدارة المركزية <span>لوحة المالك · 2.2.0</span></footer>
   </section>
  </main>
  {detail&&<Detail item={detail} onClose={()=>setDetail(null)} onAction={runAdminAction} busy={mutationBusy}/>}
 </div>;
}
function Metric({icon:Icon,title,value,note}){return <article className="metric"><div><Icon size={20}/></div><span>{title}</span><b>{Number(value).toLocaleString('ar-DZ')}</b><small>{note}</small></article>}
function Bar({label,value,total}){const pct=Math.min(100,Math.round(value/total*100));return <div className="bar-row"><div><span>{label}</span><b>{value.toLocaleString('ar-DZ')}</b></div><div className="bar-track"><i style={{width:pct+'%'}}/></div></div>}
function DataTable({title,subtitle,rows,columns,searchKeys,onSelect,exportName,quickAction,quickLabel,quickConfirm}){
 const [term,setTerm]=useState(''),[filter,setFilter]=useState('all');
 const rowFilterValues=r=>[r.status,r.platformStatus||(r.role?'active':null),r.role].filter(Boolean);
 const filterOptions=[...new Set(rows.flatMap(rowFilterValues))].sort();
 const filtered=rows.filter(r=>searchKeys.some(k=>String(r[k]??'').toLowerCase().includes(term.toLowerCase()))&&(filter==='all'||rowFilterValues(r).includes(filter)));
 return <><div className="page-title"><div><small>مركز الإدارة</small><h1>{title}</h1><p>{subtitle}</p></div><div className="title-actions"><b>{filtered.length} من {rows.length} سجل</b><button className="export" onClick={()=>downloadCsv(exportName,columns.map(c=>c[1]),filtered.map(r=>columns.map(c=>display(r[c[0]]))))}><Download size={15}/> تصدير</button></div></div>
 <div className="filters"><SearchBox value={term} onChange={setTerm}/><select value={filter} onChange={e=>setFilter(e.target.value)}><option value="all">كل الحالات والأنواع</option>{filterOptions.map(x=><option key={x} value={x}>{label(x)}</option>)}</select></div>
 <div className="table-wrap"><table><thead><tr>{columns.map(c=><th key={c[0]}>{c[1]}</th>)}<th>الإجراءات</th></tr></thead><tbody>{filtered.map(r=><tr key={r.id}>{columns.map(c=><td key={c[0]}>{['status','role','platformStatus'].includes(c[0])?<Pill value={c[0]==='platformStatus'?(r.platformStatus||'active'):r[c[0]]}/>:c[0].toLowerCase().includes('date')||c[0].endsWith('At')?fmtDate(r[c[0]]):display(r[c[0]])}</td>)}<td><div className="row-actions"><button className="row-action" onClick={()=>onSelect({kind:title.includes('محلات')?'محل':'حساب',...r})}><Eye size={15}/> تفاصيل</button>{quickAction&&<button className={'row-action '+(r.platformStatus==='deleted'?'':'danger-action')} onClick={()=>{if(window.confirm(quickConfirm(r)))quickAction(r);}}>{quickLabel(r)}</button>}</div></td></tr>)}</tbody></table>{!filtered.length&&<div className="empty">لا توجد نتائج مطابقة.</div>}</div></>;
}
function Reservations({rows,shops,searchable=false,onSelect}){
 const [term,setTerm]=useState(''),[status,setStatus]=useState('all');
 const list=rows.filter(r=>(!searchable||[r.customerName,r.customerPhone,r.shopId,r.id,String(r.queueNumber)].join(' ').toLowerCase().includes(term.toLowerCase()))&&(status==='all'||r.status===status));
 return <>{searchable&&<div className="filters"><SearchBox value={term} onChange={setTerm} placeholder="ابحث بالزبون أو الهاتف أو رقم الدور أو المحل…"/><select value={status} onChange={e=>setStatus(e.target.value)}><option value="all">كل الحالات</option>{['waiting','called','serving','completed','cancelled','skipped'].map(s=><option key={s} value={s}>{label(s)}</option>)}</select></div>}<div className="table-wrap"><table><thead><tr><th>الدور</th><th>الزبون</th><th>الهاتف</th><th>المحل</th><th>الحالة</th><th>المصدر</th><th>وقت الحجز</th>{onSelect&&<th>التفاصيل</th>}</tr></thead><tbody>{list.map(r=><tr key={r.id}><td>#{r.queueNumber??'—'}</td><td>{r.customerName||'زبون مباشر'}</td><td>{r.customerPhone||'—'}</td><td>{shops.find(s=>s.id===r.shopId)?.name||r.shopId}</td><td><Pill value={r.status}/></td><td>{r.source==='walk_in'?'مباشر':'عن بُعد'}</td><td>{fmtDate(r.createdAt)}</td>{onSelect&&<td><button className="row-action" onClick={()=>onSelect({kind:'حجز',...r})}><Eye size={15}/> عرض</button></td>}</tr>)}</tbody></table>{!list.length&&<div className="empty">لا توجد سجلات مطابقة.</div>}</div></>;
}
function Subscriptions({shops,onSelect}){
 const rows=shops.map(subscriptionOf),trial=rows.filter(x=>x.trial),known=rows.filter(x=>x.status!=='غير محدد');
 return <><div className="page-title"><div><small>الفوترة والخطط</small><h1>الاشتراكات والتجربة</h1><p>قراءة الحقول المتوفرة فعلياً في مستندات المحلات؛ تُنفّذ التغييرات بمعاملات Firestore، وتتحقق قواعد الأمان من صلاحية المالك وتسجل كل تعديل.</p></div><b>{known.length} اشتراك ببيانات معروفة</b></div>
 <div className="stats"><Metric icon={CreditCard} title="محلات ببيانات اشتراك" value={known.length} note="من المحلات المحملة"/><Metric icon={Clock3} title="حقول تجربة موجودة" value={trial.length} note="حسب وجود تاريخ انتهاء تجربة"/><Metric icon={Store} title="محلات دون بيانات اشتراك" value={shops.length-known.length} note="تحتاج تهيئة سياسة الاشتراك"/></div>
 <div className="table-wrap"><table><thead><tr><th>المحل</th><th>الخطة</th><th>الحالة</th><th>تاريخ الانتهاء / التجربة</th><th>التفاصيل</th></tr></thead><tbody>{rows.map(x=><tr key={x.shop.id}><td>{x.shop.name||x.shop.id}</td><td>{label(x.plan)}</td><td><Pill value={x.status}/></td><td>{fmtDate(x.end)}</td><td><button className="row-action" onClick={()=>onSelect({kind:'اشتراك محل',...x.shop})}><Eye size={15}/> عرض</button></td></tr>)}</tbody></table>{!rows.length&&<div className="empty">لا توجد محلات بعد.</div>}</div></>;
}
function Reports({data,stats}){
 const byStatus=['waiting','called','serving','completed','cancelled','skipped'].map(s=>({name:label(s),value:data.reservations.filter(r=>r.status===s).length}));
 const byCity=Object.entries(data.shops.reduce((a,s)=>{const k=s.city||'غير محدد';a[k]=(a[k]||0)+1;return a;},{})).sort((a,b)=>b[1]-a[1]).slice(0,8);
 return <><div className="page-title"><div><small>التحليل والإحصاءات</small><h1>تقارير المنصة</h1><p>ملخص مبني على السجلات المحملة فقط وليس إجمالي العمر التشغيلي.</p></div><button className="export" onClick={()=>downloadCsv('barberly-report.csv',['المؤشر','القيمة'],[['الحسابات',stats.users],['الحلاقون',stats.barbers],['الزبائن',stats.customers],['المحلات',stats.shops],['المحلات المفتوحة',stats.open],['الحجوزات النشطة',stats.active],['المكتملة',stats.completed],['الملغاة أو الغياب',stats.cancelled]])}><Download size={16}/> تصدير التقرير</button></div>
 <div className="stats"><Metric icon={Users} title="الحسابات" value={stats.users} note="ضمن أحدث 1000 ملف"/><Metric icon={Store} title="المحلات" value={stats.shops} note="ضمن آخر 500 محل"/><Metric icon={Activity} title="نسبة إكمال الحجوزات" value={(data.reservations.length?Math.round(stats.completed/data.reservations.length*100):0)+'%'} note="من أحدث 500 حجز"/><Metric icon={CalendarDays} title="نسبة الإلغاء والغياب" value={(data.reservations.length?Math.round(stats.cancelled/data.reservations.length*100):0)+'%'} note="من أحدث 500 حجز"/></div>
 <div className="grid-two"><div className="panel"><h3>الحجوزات حسب الحالة</h3>{byStatus.map(x=><Bar key={x.name} label={x.name} value={x.value} total={Math.max(data.reservations.length,1)}/>)}</div><div className="panel"><h3>المحلات حسب المدينة</h3>{byCity.length?byCity.map(([city,n])=><Bar key={city} label={city} value={n} total={Math.max(stats.shops,1)}/>):<div className="empty">لا توجد بيانات مدن.</div>}</div></div>
 </>;
}
function AuditLogs({rows,loading,onRefresh}){
 const actionNames={
  'shop.update':'تعديل بيانات محل',
  'account.suspend':'تعليق حساب',
  'account.reactivate':'إعادة تفعيل حساب',
  'subscription.update':'تعديل اشتراك',
  'reservation.transition':'تغيير حالة حجز',
  'account.profile.update':'تعديل بيانات حساب',
  'shop.archive':'حذف/أرشفة محل', 'shop.restore':'استعادة محل',
  'account.delete':'حذف حساب من المنصة', 'account.restore':'استعادة حساب'
 };
 return <>
  <div className="page-title"><div><small>الأمان والمساءلة</small><h1>سجل العمليات الإدارية</h1><p>سجل متسلسل للعمليات التي نفذها المالك عبر قواعد Firestore المقيدة.</p></div><div className="title-actions"><b>{rows.length} سجل محمّل</b><button className="export" disabled={loading} onClick={onRefresh}><RefreshCw size={15}/> {loading?'جارٍ التحديث…':'تحديث السجل'}</button></div></div>
  <div className="table-wrap"><table><thead><tr><th>التاريخ</th><th>الإجراء</th><th>نوع السجل</th><th>معرّف الهدف</th><th>المنفّذ</th><th>التفاصيل</th></tr></thead><tbody>
   {rows.map(row=><tr key={row.id}><td>{row.createdAt?fmtDate(row.createdAt):'—'}</td><td>{actionNames[row.action]||row.action||'—'}</td><td>{row.targetType||'—'}</td><td>{row.targetId||'—'}</td><td>{row.actorUid||'—'}</td><td><details><summary>قبل / بعد</summary><pre className="audit-json">{JSON.stringify({before:row.before,after:row.after},null,2)}</pre></details></td></tr>)}
  </tbody></table>{loading&&!rows.length?<div className="empty">جارٍ تحميل سجل العمليات…</div>:!rows.length?<div className="empty">لا توجد عمليات إدارية مسجلة بعد.</div>:null}</div>
 </>;
}
function inputDate(value){
 const millis=dateValue(value);
 return millis?new Date(millis).toISOString().slice(0,10):'';
}
function Detail({item,onClose,onAction,busy}){
 const action=(name,payload)=>{if(!busy)onAction(name,payload);};
 const shopId=item.shopId||item.id;
 const uid=item.uid||item.id;
 const reservationId=item.id;
 const isShop=['محل','اشتراك محل'].includes(item.kind);
 const isAccount=item.kind==='حساب';
 const isReservation=item.kind==='حجز';
 const suspended=item.platformStatus==='suspended';
 const deleted=item.platformStatus==='deleted';
 const [shopForm,setShopForm]=useState({name:item.name||'',city:item.city||'',phone:item.phone||'',averageServiceMinutes:String(item.averageServiceMinutes??20)});
 const [accountForm,setAccountForm]=useState({displayName:item.displayName||'',phoneNumber:item.phoneNumber||''});
 const [subscriptionForm,setSubscriptionForm]=useState({
  plan:item.plan||item.subscriptionPlan||'free',
  status:item.subscriptionStatus||'trial',
  trialEndsAt:inputDate(item.trialEndsAt||item.trialEnd||(item.trialStartedAt?new Date(dateValue(item.trialStartedAt)+14*24*60*60*1000):null)),
  subscriptionEndsAt:inputDate(item.subscriptionEndsAt||item.currentPeriodEnd),
 });
 const nextStates={waiting:['called','cancelled','skipped'],called:['serving','cancelled','skipped'],serving:['completed']};
 const saveShop=e=>{
  e.preventDefault();
  const minutes=Number(shopForm.averageServiceMinutes);
  if(!shopForm.name.trim()||!shopForm.city.trim()||!Number.isInteger(minutes)||minutes<5||minutes>120){window.alert('تحقق من الاسم والمدينة ومتوسط مدة الخدمة (5 إلى 120 دقيقة).');return;}
  action('adminUpdateShop',{shopId,name:shopForm.name.trim(),city:shopForm.city.trim(),phone:shopForm.phone.trim(),averageServiceMinutes:minutes});
 };
 const saveAccount=e=>{
  e.preventDefault();
  if(accountForm.displayName.trim().length<2||!isValidAlgerianPhone(accountForm.phoneNumber)){window.alert('تحقق من الاسم ورقم الهاتف بصيغة +213XXXXXXXXX.');return;}
  action('adminUpdateAccountProfile',{uid,displayName:accountForm.displayName.trim(),phoneNumber:accountForm.phoneNumber.trim()});
 };
 const saveSubscription=e=>{
  e.preventDefault();
  const toMillis=v=>v?Date.parse(v+'T23:59:59.000Z'):null;
  const trial=toMillis(subscriptionForm.trialEndsAt),end=toMillis(subscriptionForm.subscriptionEndsAt);
  if((subscriptionForm.trialEndsAt&&Number.isNaN(trial))||(subscriptionForm.subscriptionEndsAt&&Number.isNaN(end))){window.alert('صيغة التاريخ غير صحيحة.');return;}
  if(subscriptionForm.status==='trial'&&(!trial||trial<=Date.now())){window.alert('حدد تاريخ نهاية للتجربة يقع في المستقبل.');return;}
  if(subscriptionForm.status==='active'&&subscriptionForm.plan==='free'){window.alert('اختر الخطة الشهرية أو السنوية لتفعيل الاشتراك.');return;}
  if(subscriptionForm.status==='active'&&(!end||end<=Date.now())){window.alert('حدد تاريخ نهاية للاشتراك يقع في المستقبل.');return;}
  action('adminUpdateSubscription',{shopId:item.id,plan:subscriptionForm.plan,status:subscriptionForm.status,trialEndsAtMillis:trial,subscriptionEndsAtMillis:end});
 };
 return <div className="detail-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget&&!busy)onClose();}}>
  <section className="detail-panel"><div className="detail-head"><div><small>ملف تفصيلي وإجراءات إدارية</small><h2>{item.kind||'تفاصيل'}</h2></div><button className="icon-btn" onClick={onClose} disabled={busy}><X/></button></div>
   <div className="detail-list">{Object.entries(item).filter(([k])=>k!=='kind').map(([k,v])=><div key={k}><span>{k}</span><b>{k.toLowerCase().includes('date')||k.endsWith('At')||k.toLowerCase().includes('end')?fmtDate(v):display(v)}</b></div>)}</div>
   {isShop&&<div className="detail-actions"><b>إدارة المحل والتشغيل</b>
    <form className="admin-form" onSubmit={saveShop}>
     <label>اسم المحل<input value={shopForm.name} onChange={e=>setShopForm({...shopForm,name:e.target.value})} maxLength={100} required/></label>
     <label>المدينة<input value={shopForm.city} onChange={e=>setShopForm({...shopForm,city:e.target.value})} maxLength={100} required/></label>
     <label>الهاتف<input value={shopForm.phone} onChange={e=>setShopForm({...shopForm,phone:e.target.value})} maxLength={24}/></label>
     <label>متوسط مدة الخدمة (دقيقة)<input type="number" min="5" max="120" value={shopForm.averageServiceMinutes} onChange={e=>setShopForm({...shopForm,averageServiceMinutes:e.target.value})}/></label>
     <button className="primary" disabled={busy}>حفظ بيانات المحل</button>
    </form>
    <div className="action-row"><button className="export" disabled={busy||item.status==='open'||deleted} onClick={()=>action('adminUpdateShop',{shopId,status:'open'})}>فتح المحل</button><button className="export" disabled={busy||item.status==='closed'||deleted} onClick={()=>action('adminUpdateShop',{shopId,status:'closed'})}>إغلاق المحل</button><button className={'export '+(deleted?'':'danger-action')} disabled={busy} onClick={()=>{if(window.confirm(deleted?'استعادة المحل إلى المنصة؟ سيبقى مغلقاً حتى تفتحه يدوياً.':'حذف المحل من المنصة وأرشفة سجلاته دون محو الحجوزات والتقييمات؟'))action(deleted?'adminRestoreShop':'adminArchiveShop',{shopId});}}>{deleted?'استعادة المحل':'حذف المحل'}</button></div><p className="form-hint">الحذف هنا آمن وقابل للاستعادة: يُخفى المحل عن الخدمة ولا تُمحى الحجوزات أو التقييمات التاريخية. لا يمكن أرشفة محل لديه أدوار نشطة.</p>
   </div>}
   {isAccount&&<div className="detail-actions"><b>إدارة الحساب</b>
    <form className="admin-form" onSubmit={saveAccount}>
     <label>اسم صاحب الحساب<input value={accountForm.displayName} onChange={e=>setAccountForm({...accountForm,displayName:e.target.value})} maxLength={80} required/></label>
     <label>الهاتف الجزائري<input dir="ltr" value={accountForm.phoneNumber} onChange={e=>setAccountForm({...accountForm,phoneNumber:e.target.value})} maxLength={13} required/></label>
     <button className="primary" disabled={busy}>حفظ بيانات الحساب</button>
    </form>
    <div className="action-row">{!deleted&&<button className={'export '+(suspended?'':'danger-action')} disabled={busy} onClick={()=>{if(window.confirm(suspended?'إعادة تفعيل الحساب داخل BARBERLY؟':'تعليق الحساب داخل BARBERLY ومنعه من استخدام خدمات المنصة؟'))action('adminSetAccountStatus',{uid,suspended:!suspended});}}>{suspended?'إعادة تفعيل الحساب':'تعليق الحساب'}</button>}<button className={'export '+(deleted?'':'danger-action')} disabled={busy} onClick={()=>{if(window.confirm(deleted?'استعادة الحساب إلى BARBERLY؟':'حذف الحساب من خدمات BARBERLY؟ سيُمنع من الاستخدام مع الاحتفاظ بسجله التاريخي وإمكانية الاستعادة.'))action(deleted?'adminRestoreAccount':'adminDeleteAccount',{uid});}}>{deleted?'استعادة الحساب':'حذف الحساب'}</button></div>
    <p className="form-hint">التعليق أو الحذف المنطقي يمنع استخدام خدمات BARBERLY، لكنه لا يحذف مستخدم Firebase Authentication ولا يمحو سجلاته التاريخية.</p>
   </div>}
   {isReservation&&<div className="detail-actions"><b>إدارة الحجز والطابور</b><div className="action-row">
    {(nextStates[item.status]||[]).map(status=><button key={status} className="export" disabled={busy} onClick={()=>{if(window.confirm('تأكيد تغيير حالة الحجز إلى '+label(status)+'؟'))action('adminTransitionReservation',{shopId:item.shopId,reservationId,status});}}>{label(status)}</button>)}
   </div><p className="form-hint">تُحدّث حالة الحجز والطابور والمرجع النشط في معاملة واحدة.</p></div>}
   {item.kind==='اشتراك محل'&&<div className="detail-actions"><b>إدارة الخطة وفترة التجربة</b>
    <form className="admin-form" onSubmit={saveSubscription}>
     <label>الخطة<select value={subscriptionForm.plan} onChange={e=>setSubscriptionForm({...subscriptionForm,plan:e.target.value})}><option value="free">مجانية</option><option value="monthly">شهرية</option><option value="yearly">سنوية</option></select></label>
     <label>حالة الاشتراك<select value={subscriptionForm.status} onChange={e=>setSubscriptionForm({...subscriptionForm,status:e.target.value})}><option value="trial">تجريبي</option><option value="active">نشط</option><option value="expired">منتهٍ</option><option value="cancelled">ملغى</option></select></label>
     <label>نهاية التجربة<input type="date" value={subscriptionForm.trialEndsAt} onChange={e=>setSubscriptionForm({...subscriptionForm,trialEndsAt:e.target.value})}/></label>
     <label>نهاية الاشتراك<input type="date" value={subscriptionForm.subscriptionEndsAt} onChange={e=>setSubscriptionForm({...subscriptionForm,subscriptionEndsAt:e.target.value})}/></label>
     <button className="primary" disabled={busy}>حفظ الاشتراك</button>
    </form>
    <p className="form-hint">هذه إدارة لحالة الخطة وتواريخها فقط؛ لا توجد مدفوعات أو خصم آلي.</p>
   </div>}
   {busy&&<p className="detail-foot">جارٍ تنفيذ العملية وتحديث السجلات…</p>}
   {!busy&&<p className="detail-foot">كل إجراء إداري يُسجل مع القيم السابقة واللاحقة. الحذف من المنصة قابل للاستعادة ولا يمحو السجلات التاريخية أو حساب Firebase Authentication.</p>}
  </section>
 </div>;
}
function SearchBox({value,onChange,placeholder='ابحث في السجلات…'}){return <div className="search"><Search size={18}/><input value={value} onChange={e=>onChange(e.target.value)} placeholder={placeholder}/></div>}
function Pill({value}){const good=['open','completed','barber','active'].includes(value);const bad=['closed','cancelled','skipped','expired','deleted'].includes(value);return <span className={'pill '+(good?'good':bad?'bad':'neutral')}>{label(value)}</span>}
function Info({icon:Icon,title,value,note}){return <article className="info-card"><Icon size={21}/><span>{title}</span><b>{value}</b><small>{note}</small></article>}
function Setup(){return <div className="login"><div className="setup"><div className="logo"><Scissors/> BARBERLY</div><h1>إعداد لوحة الإدارة</h1><p>سجّل تطبيق Web في Firebase ثم أضف إعداداته إلى ملف admin/.env. ستجد خطوات الإعداد في admin/README.md.</p></div></div>}
