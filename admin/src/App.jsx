import { useEffect, useMemo, useRef, useState } from 'react';
import { onAuthStateChanged, sendEmailVerification, sendPasswordResetEmail, signInWithEmailAndPassword, signOut } from 'firebase/auth';
import { collection, collectionGroup, deleteField, doc, getDoc, getDocs, limit, orderBy, query, serverTimestamp, Timestamp, writeBatch } from 'firebase/firestore';
import { Activity, CalendarDays, ChevronLeft, ExternalLink, LayoutDashboard, LogOut, Menu, RefreshCw, Scissors, Search, ShieldCheck, Store, Users, X, AlertCircle, Download, CreditCard, BarChart3, Eye, Clock3, Database, FileText } from 'lucide-react';
import { auth, db, configured } from './firebase';

const pages = [
 ['home','نظرة عامة',LayoutDashboard],['shops','المحلات',Store],['users','الحسابات',Users],
 ['reservations','الحجوزات',CalendarDays],['subscriptions','الاشتراكات',CreditCard],
 ['reports','التقارير',BarChart3],['audit','سجل العمليات',FileText],['updates','التحديثات',RefreshCw],['system','حالة النظام',Database],
];
const fmtDate = v => { if(!v)return '—'; const d=typeof v.toDate==='function'?v.toDate():new Date(v); return Number.isNaN(d.getTime())?'—':new Intl.DateTimeFormat('ar-DZ',{dateStyle:'medium',timeStyle:'short'}).format(d); };
const dateValue = v => { if(!v)return 0; const d=typeof v.toDate==='function'?v.toDate():new Date(v); return Number.isNaN(d.getTime())?0:d.getTime(); };
const label = s => ({open:'مفتوح',closed:'مغلق',suspended:'معلّق',break:'استراحة',waiting:'في الانتظار',called:'تم النداء',serving:'قيد الخدمة',completed:'مكتمل',cancelled:'ملغى',skipped:'لم يحضر',barber:'حلاق',customer:'زبون',active:'نشط',trial:'تجريبي',expired:'منتهٍ',free:'مجاني',monthly:'شهري',yearly:'سنوي'}[s]||s||'—');
const display = v => v===null||v===undefined||v===''?'—':typeof v==='object'?(v.toDate?fmtDate(v):JSON.stringify(v)):String(v);
const csvCell = v => '"' + String(v??'').replaceAll('"','""') + '"';
function downloadCsv(name, headers, rows) {
 const csv='\uFEFF'+[headers.map(x=>csvCell(x)).join(','),...rows.map(row=>row.map(x=>csvCell(x)).join(','))].join('\r\n');
 const url=URL.createObjectURL(new Blob([csv],{type:'text/csv;charset=utf-8'}));
 const a=document.createElement('a'); a.href=url; a.download=name; a.click(); URL.revokeObjectURL(url);
}
function subscriptionOf(shop) {
 const raw=shop.subscriptionStatus||shop.subscription?.status||shop.planStatus||'غير محدد';
 const plan=shop.plan||shop.subscription?.plan||shop.subscriptionPlan||'—';
 const end=shop.subscriptionEndsAt||shop.currentPeriodEnd||shop.trialEndsAt||shop.trialEnd||null;
 return {status:raw,plan,end,trial:!!(shop.trialEndsAt||shop.trialEnd),shop};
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
    getDocs(query(collection(db,'profiles'),limit(1000))),
    getDocs(query(collection(db,'shops'),limit(500))),
    getDocs(query(collectionGroup(db,'reservations'),orderBy('createdAt','desc'),limit(500))),
   ]);
   setData({
    profiles:p.docs.map(x=>({id:x.id,...x.data()})),
    shops:s.docs.map(x=>({id:x.id,...x.data()})),
    reservations:r.docs.map(x=>({id:x.id,shopId:x.ref.parent.parent?.id||'',...x.data()})),
   });setSynced(new Date());
  }catch(e){setError('تعذر تحميل البيانات: '+e.message);}
  finally{setLoading(false);}
 };
 useEffect(()=>{if(allowed)refresh();},[allowed]);
 const runAdminAction=async(name,payload)=>{
  if(!user?.uid){setError('انتهت جلسة المالك. سجّل الدخول مجدداً.');return;}
  setMutationBusy(true);setError('');
  try{
   let targetRef,patch={},auditAction='',targetType='',targetId='',before={},after={};
   if(name==='adminUpdateShop'){
    targetId=payload.shopId;targetType='shop';auditAction='shop.update';
    patch={};
    if(payload.name!==undefined){if(typeof payload.name!=='string'||payload.name.trim().length<2||payload.name.trim().length>80)throw new Error('اسم المحل يجب أن يكون بين حرفين و80 حرفاً.');patch.name=payload.name.trim();}
    if(payload.city!==undefined){if(typeof payload.city!=='string'||payload.city.trim().length<2||payload.city.trim().length>80)throw new Error('اسم المدينة يجب أن يكون بين حرفين و80 حرفاً.');patch.city=payload.city.trim();}
    if(payload.phone!==undefined){if(typeof payload.phone!=='string'||payload.phone.trim().length>24)throw new Error('رقم الهاتف غير صالح.');patch.phone=payload.phone.trim();}
    if(payload.status!==undefined){if(!['open','closed','suspended'].includes(payload.status))throw new Error('حالة المحل غير مدعومة.');patch.status=payload.status;}
    if(!Object.keys(patch).length)throw new Error('لم يتم تحديد أي تغيير.');
    targetRef=doc(db,'shops',targetId);
   }else if(name==='adminUpdateAccountProfile'){
    targetId=payload.uid;targetType='profile';auditAction='account.profile.update';
    if(targetId===user.uid)throw new Error('لا يمكن تعديل ملف حساب المالك من هذه الصفحة.');
    if(typeof payload.displayName!=='string'||payload.displayName.trim().length<2||payload.displayName.trim().length>80)throw new Error('الاسم يجب أن يكون بين حرفين و80 حرفاً.');
    if(typeof payload.phoneNumber!=='string'||!/^\+213[0-9]{9}$/.test(payload.phoneNumber.trim()))throw new Error('رقم الهاتف يجب أن يكون بالصيغة +213 متبوعاً بتسعة أرقام.');
    patch={displayName:payload.displayName.trim(),phoneNumber:payload.phoneNumber.trim()};
    targetRef=doc(db,'profiles',targetId);
   }else if(name==='adminSetAccountStatus'){
    targetId=payload.uid;targetType='profile';
    if(targetId===user.uid)throw new Error('لا يمكنك تعليق حساب المالك الذي تستخدمه.');
    if(typeof payload.suspended!=='boolean')throw new Error('حالة التعليق غير صالحة.');
    auditAction=payload.suspended?'account.suspend':'account.reactivate';
    patch={platformStatus:payload.suspended?'suspended':'active'};
    if(payload.suspended){patch.suspendedAt=serverTimestamp();patch.suspendedBy=user.uid;}
    else{patch.suspendedAt=deleteField();patch.suspendedBy=deleteField();}
    targetRef=doc(db,'profiles',targetId);
   }else if(name==='adminUpdateSubscription'){
    targetId=payload.shopId;targetType='shop';auditAction='subscription.update';
    if(!['free','monthly','yearly'].includes(payload.plan))throw new Error('خطة الاشتراك غير معروفة.');
    if(!['active','trial','expired','cancelled'].includes(payload.status))throw new Error('حالة الاشتراك غير معروفة.');
    if(payload.status==='trial'&&!payload.trialEndsAtMillis)throw new Error('حدد تاريخ نهاية الفترة التجريبية.');
    if(payload.status==='active'&&payload.plan!=='free'&&!payload.subscriptionEndsAtMillis)throw new Error('حدد تاريخ نهاية الاشتراك.');
    const trial=payload.trialEndsAtMillis?Timestamp.fromMillis(payload.trialEndsAtMillis):null;
    const end=payload.subscriptionEndsAtMillis?Timestamp.fromMillis(payload.subscriptionEndsAtMillis):null;
    patch={subscriptionStatus:payload.status,plan:payload.plan,subscriptionPlan:payload.plan,
     trialEndsAt:trial||deleteField(),subscriptionEndsAt:end||deleteField(),
     subscriptionUpdatedAt:serverTimestamp(),subscriptionUpdatedBy:user.uid};
    after={subscriptionStatus:payload.status,plan:payload.plan,
     trialEndsAtMillis:trial?.toMillis()??null,subscriptionEndsAtMillis:end?.toMillis()??null};
    targetRef=doc(db,'shops',targetId);
   }else if(name==='adminTransitionReservation'){
    throw new Error('تغيير حالة الدور غير متاح من لوحة المالك المجانية؛ استخدم تطبيق الحلاق حتى تبقى عدادات الطابور والحجز متزامنة.');
   }else{
    throw new Error('هذا الإجراء غير مدعوم.');
   }
   const snapshot=await getDoc(targetRef);
   if(!snapshot.exists())throw new Error('السجل المطلوب غير موجود.');
   const current=snapshot.data();
   if(name==='adminSetAccountStatus'&&!['barber','customer'].includes(current.role))throw new Error('لا يمكن تعليق هذا النوع من الحسابات.');
   if(name==='adminUpdateAccountProfile'&&!['barber','customer'].includes(current.role))throw new Error('نوع الحساب غير قابل للتعديل.');
   if(name==='adminUpdateSubscription'){
    before={subscriptionStatus:current.subscriptionStatus??null,plan:current.plan??current.subscriptionPlan??null,
     trialEndsAtMillis:current.trialEndsAt?.toMillis?.()??null,
     subscriptionEndsAtMillis:current.subscriptionEndsAt?.toMillis?.()??null};
   }else{
    for(const key of Object.keys(patch)){
     if(key==='suspendedAt'||key==='suspendedBy')continue;
     before[key]=current[key]??null;after[key]=patch[key];
    }
   }
   patch.updatedAt=serverTimestamp();patch.updatedBy=user.uid;
   const auditRef=doc(collection(db,'adminAuditLogs'));
   const batch=writeBatch(db);
   batch.update(targetRef,patch);
   batch.set(auditRef,{actorUid:user.uid,action:auditAction,targetType,targetId,before,after,createdAt:serverTimestamp()});
   await batch.commit();
   await refresh();
   if(page==='audit')await refreshAuditLogs();
   setDetail(null);
  }catch(e){setError(e.message||'تعذر تنفيذ العملية الإدارية.');}
  finally{setMutationBusy(false);}
 };
 const refreshAuditLogs=async()=>{
  if(!allowed)return;
  setAuditLoading(true);setError('');
  try{
   const snapshot=await getDocs(query(collection(db,'adminAuditLogs'),orderBy('createdAt','desc'),limit(100)));
   setAuditLogs(snapshot.docs.map(entry=>{const row=entry.data();return {...row,id:entry.id,createdAtMillis:row.createdAt?.toMillis?.()??null};}));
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
     </div>
     <div className="grid-two"><div className="panel"><div className="panel-head"><div><h3>توزيع الحسابات</h3><p>ضمن السجلات المحملة</p></div></div><Bar label="الحلاقون" value={stats.barbers} total={Math.max(stats.users,1)}/><Bar label="الزبائن" value={stats.customers} total={Math.max(stats.users,1)}/></div>
      <div className="panel"><div className="panel-head"><div><h3>حالة المحلات</h3><p>حالة التشغيل الحالية</p></div></div><Bar label="مفتوح" value={stats.open} total={Math.max(stats.shops,1)}/><Bar label="مغلق / استراحة" value={stats.shops-stats.open} total={Math.max(stats.shops,1)}/></div></div>
     <div className="panel"><div className="panel-head"><div><h3>أحدث الحجوزات</h3><p>آخر السجلات المتاحة من المحلات</p></div><button className="link" onClick={()=>setPage('reservations')}>عرض الكل ←</button></div><Reservations rows={data.reservations.slice(0,8)} shops={data.shops} onSelect={setDetail}/></div>
    </>}
    {page==='shops'&&<DataTable title="إدارة المحلات" subtitle="ملفات المحلات وبيانات المالك والحالة والتشغيل." rows={data.shops} columns={[['name','اسم المحل'],['city','المدينة'],['status','الحالة'],['ownerId','معرّف المالك'],['createdAt','تاريخ الإنشاء']]} searchKeys={['name','city','ownerId','id']} onSelect={setDetail} exportName="barberly-shops.csv"/>}
    {page==='users'&&<DataTable title="إدارة الحسابات" subtitle="ملفات الحلاقين والزبائن والاتصال والارتباط بالمحل." rows={data.profiles} columns={[['displayName','الاسم'],['role','نوع الحساب'],['platformStatus','حالة المنصة'],['email','البريد الإلكتروني'],['phoneNumber','الهاتف'],['shopName','المحل المرتبط'],['createdAt','تاريخ التسجيل']]} searchKeys={['displayName','email','phoneNumber','uid','shopName']} onSelect={setDetail} exportName="barberly-accounts.csv"/>}
    {page==='reservations'&&<><div className="page-title"><div><small>مركز المتابعة</small><h1>الحجوزات والطوابير</h1><p>بحث حسب الزبون أو المحل أو رقم الدور والحالة.</p></div><button className="export" onClick={()=>downloadCsv('barberly-reservations.csv',['رقم الدور','الزبون','الهاتف','المحل','الحالة','المصدر','وقت الحجز'],data.reservations.map(r=>[r.queueNumber,r.customerName,r.customerPhone,r.shopId,label(r.status),r.source,fmtDate(r.createdAt)]))}><Download size={16}/> تصدير CSV</button></div><Reservations rows={data.reservations} shops={data.shops} searchable onSelect={setDetail}/></>}
    {page==='subscriptions'&&<Subscriptions shops={data.shops} onSelect={setDetail}/>}
    {page==='reports'&&<Reports data={data} stats={stats}/>}
    {page==='audit'&&<AuditLogs rows={auditLogs} loading={auditLoading} onRefresh={refreshAuditLogs}/>}
    {page==='updates'&&<><div className="page-title"><div><small>قناة الإصدارات</small><h1>تحديثات التطبيقات</h1><p>الوصول إلى الإصدارات المنشورة لكل تطبيق.</p></div></div><div className="update-cards"><a href="https://github.com/barberly-dev/BARBERLY-Updates/releases" target="_blank" rel="noreferrer"><Scissors/><b>تطبيق الحلاق</b><span>فتح قناة الإصدارات <ExternalLink size={15}/></span></a><a href="https://github.com/barberly-dev/BARBERLY-Updates/releases" target="_blank" rel="noreferrer"><Users/><b>تطبيق الزبون</b><span>فتح قناة الإصدارات <ExternalLink size={15}/></span></a></div><div className="note"><ShieldCheck/><p>تعرض هذه الصفحة قناة الإصدارات. نشر إصدار جديد يتم عبر مسار GitHub Actions المعتمد، ولا تنشر اللوحة ملفات APK مباشرة.</p></div></>}
    {page==='system'&&<><div className="page-title"><div><small>المراقبة التقنية</small><h1>حالة النظام والاتصال</h1><p>معلومات الاتصال ومصدر البيانات وآخر مزامنة.</p></div></div><div className="system-grid"><Info icon={ShieldCheck} title="مصادقة المالك" value="متحقق" note="البريد مؤكد وسجل admins/{UID} يحمل role = owner"/><Info icon={Database} title="قاعدة البيانات" value="Firestore" note="المشروع الحالي barberly-1f089 · europe-west1"/><Info icon={Clock3} title="آخر مزامنة" value={synced?fmtDate(synced):'لم تتم'} note="المزامنة يدوية عبر زر التحديث"/><Info icon={FileText} title="حدود القراءة" value="1000 / 500 / 500" note="حسابات / محلات / حجوزات في كل مزامنة"/></div><div className="note"><ShieldCheck/><p>تُنفّذ تعديلات المالك المحددة مباشرة عبر دفعات Firestore، وتتحقق القواعد من حساب المالك والحقول المسموح بها. لا تُفتح صلاحية كتابة عامة، ولا تُعطّل هذه الإجراءات حساب Firebase Authentication.</p></div></>}
    <footer>BARBERLY · لوحة الإدارة المركزية <span>لوحة المالك · 2.0.0</span></footer>
   </section>
  </main>
  {detail&&<Detail item={detail} onClose={()=>setDetail(null)} onAction={runAdminAction} busy={mutationBusy}/>}
 </div>;
}
function Metric({icon:Icon,title,value,note}){return <article className="metric"><div><Icon size={20}/></div><span>{title}</span><b>{Number(value).toLocaleString('ar-DZ')}</b><small>{note}</small></article>}
function Bar({label,value,total}){const pct=Math.min(100,Math.round(value/total*100));return <div className="bar-row"><div><span>{label}</span><b>{value.toLocaleString('ar-DZ')}</b></div><div className="bar-track"><i style={{width:pct+'%'}}/></div></div>}
function DataTable({title,subtitle,rows,columns,searchKeys,onSelect,exportName}){
 const [term,setTerm]=useState(''),[filter,setFilter]=useState('all');
 const filtered=rows.filter(r=>searchKeys.some(k=>String(r[k]??'').toLowerCase().includes(term.toLowerCase()))&&(filter==='all'||(r.status||r.role)===filter));
 return <><div className="page-title"><div><small>مركز الإدارة</small><h1>{title}</h1><p>{subtitle}</p></div><div className="title-actions"><b>{filtered.length} من {rows.length} سجل</b><button className="export" onClick={()=>downloadCsv(exportName,columns.map(c=>c[1]),filtered.map(r=>columns.map(c=>display(r[c[0]]))))}><Download size={15}/> تصدير</button></div></div>
 <div className="filters"><SearchBox value={term} onChange={setTerm}/><select value={filter} onChange={e=>setFilter(e.target.value)}><option value="all">كل الحالات والأنواع</option>{[...new Set(rows.map(r=>r.status||r.role).filter(Boolean))].map(x=><option key={x} value={x}>{label(x)}</option>)}</select></div>
 <div className="table-wrap"><table><thead><tr>{columns.map(c=><th key={c[0]}>{c[1]}</th>)}<th>التفاصيل</th></tr></thead><tbody>{filtered.map(r=><tr key={r.id}>{columns.map(c=><td key={c[0]}>{['status','role'].includes(c[0])?<Pill value={r[c[0]]}/>:c[0].toLowerCase().includes('date')||c[0].endsWith('At')?fmtDate(r[c[0]]):display(r[c[0]])}</td>)}<td><button className="row-action" onClick={()=>onSelect({kind:title.includes('محلات')?'محل':'حساب',...r})}><Eye size={15}/> عرض</button></td></tr>)}</tbody></table>{!filtered.length&&<div className="empty">لا توجد نتائج مطابقة.</div>}</div></>;
}
function Reservations({rows,shops,searchable=false,onSelect}){
 const [term,setTerm]=useState(''),[status,setStatus]=useState('all');
 const list=rows.filter(r=>(!searchable||[r.customerName,r.customerPhone,r.shopId,r.id,String(r.queueNumber)].join(' ').toLowerCase().includes(term.toLowerCase()))&&(status==='all'||r.status===status));
 return <>{searchable&&<div className="filters"><SearchBox value={term} onChange={setTerm} placeholder="ابحث بالزبون أو الهاتف أو رقم الدور أو المحل…"/><select value={status} onChange={e=>setStatus(e.target.value)}><option value="all">كل الحالات</option>{['waiting','called','serving','completed','cancelled','skipped'].map(s=><option key={s} value={s}>{label(s)}</option>)}</select></div>}<div className="table-wrap"><table><thead><tr><th>الدور</th><th>الزبون</th><th>الهاتف</th><th>المحل</th><th>الحالة</th><th>المصدر</th><th>وقت الحجز</th>{onSelect&&<th>التفاصيل</th>}</tr></thead><tbody>{list.map(r=><tr key={r.id}><td>#{r.queueNumber??'—'}</td><td>{r.customerName||'زبون مباشر'}</td><td>{r.customerPhone||'—'}</td><td>{shops.find(s=>s.id===r.shopId)?.name||r.shopId}</td><td><Pill value={r.status}/></td><td>{r.source==='walk_in'?'مباشر':'عن بُعد'}</td><td>{fmtDate(r.createdAt)}</td>{onSelect&&<td><button className="row-action" onClick={()=>onSelect({kind:'حجز',...r})}><Eye size={15}/> عرض</button></td>}</tr>)}</tbody></table>{!list.length&&<div className="empty">لا توجد سجلات مطابقة.</div>}</div></>;
}
function Subscriptions({shops,onSelect}){
 const rows=shops.map(subscriptionOf),trial=rows.filter(x=>x.trial),known=rows.filter(x=>x.status!=='غير محدد');
 return <><div className="page-title"><div><small>الفوترة والخطط</small><h1>الاشتراكات والتجربة</h1><p>قراءة الحقول المتوفرة فعلياً في مستندات المحلات؛ تُنفّذ تغييرات الخطط من خلال وظائف خادمية تتحقق من صلاحية المالك.</p></div><b>{known.length} اشتراك ببيانات معروفة</b></div>
 <div className="stats"><Metric icon={CreditCard} title="محلات ببيانات اشتراك" value={known.length} note="من المحلات المحملة"/><Metric icon={Clock3} title="حقول تجربة موجودة" value={trial.length} note="حسب وجود تاريخ انتهاء تجربة"/><Metric icon={Store} title="محلات دون بيانات اشتراك" value={shops.length-known.length} note="تحتاج تهيئة سياسة الاشتراك"/></div>
 <div className="table-wrap"><table><thead><tr><th>المحل</th><th>الخطة</th><th>الحالة</th><th>تاريخ الانتهاء / التجربة</th><th>التفاصيل</th></tr></thead><tbody>{rows.map(x=><tr key={x.shop.id}><td>{x.shop.name||x.shop.id}</td><td>{label(x.plan)}</td><td><Pill value={x.status}/></td><td>{fmtDate(x.end)}</td><td><button className="row-action" onClick={()=>onSelect({kind:'اشتراك محل',...x.shop})}><Eye size={15}/> عرض</button></td></tr>)}</tbody></table>{!rows.length&&<div className="empty">لا توجد محلات بعد.</div>}</div></>;
}
function Reports({data,stats}){
 const byStatus=['waiting','called','serving','completed','cancelled','skipped'].map(s=>({name:label(s),value:data.reservations.filter(r=>r.status===s).length}));
 const byCity=Object.entries(data.shops.reduce((a,s)=>{const k=s.city||'غير محدد';a[k]=(a[k]||0)+1;return a;},{})).sort((a,b)=>b[1]-a[1]).slice(0,8);
 return <><div className="page-title"><div><small>التحليل والإحصاءات</small><h1>تقارير المنصة</h1><p>ملخص مبني على السجلات المحملة فقط وليس إجمالي العمر التشغيلي.</p></div><button className="export" onClick={()=>downloadCsv('barberly-report.csv',['المؤشر','القيمة'],[['الحسابات',stats.users],['الحلاقون',stats.barbers],['الزبائن',stats.customers],['المحلات',stats.shops],['المحلات المفتوحة',stats.open],['الحجوزات النشطة',stats.active],['المكتملة',stats.completed],['الملغاة أو الغياب',stats.cancelled]])}><Download size={16}/> تصدير التقرير</button></div>
 <div className="stats"><Metric icon={Users} title="الحسابات" value={stats.users} note="ضمن آخر 1000 ملف"/><Metric icon={Store} title="المحلات" value={stats.shops} note="ضمن آخر 500 محل"/><Metric icon={Activity} title="نسبة إكمال الحجوزات" value={(data.reservations.length?Math.round(stats.completed/data.reservations.length*100):0)+'%'} note="من أحدث 500 حجز"/><Metric icon={CalendarDays} title="نسبة الإلغاء والغياب" value={(data.reservations.length?Math.round(stats.cancelled/data.reservations.length*100):0)+'%'} note="من أحدث 500 حجز"/></div>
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
  'account.profile.update':'تعديل بيانات حساب'
 };
 return <>
  <div className="page-title"><div><small>الأمان والمساءلة</small><h1>سجل العمليات الإدارية</h1><p>سجل العمليات التي نفذتها لوحة المالك. السجلات لا يمكن تعديلها أو حذفها من الواجهة.</p></div><div className="title-actions"><b>{rows.length} سجل محمّل</b><button className="export" disabled={loading} onClick={onRefresh}><RefreshCw size={15}/> {loading?'جارٍ التحديث…':'تحديث السجل'}</button></div></div>
  <div className="table-wrap"><table><thead><tr><th>التاريخ</th><th>الإجراء</th><th>نوع السجل</th><th>معرّف الهدف</th><th>المنفّذ</th><th>التفاصيل</th></tr></thead><tbody>
   {rows.map(row=><tr key={row.id}><td>{row.createdAtMillis?fmtDate(new Date(row.createdAtMillis)):'—'}</td><td>{actionNames[row.action]||row.action||'—'}</td><td>{row.targetType||'—'}</td><td>{row.targetId||'—'}</td><td>{row.actorUid||'—'}</td><td><details><summary>قبل / بعد</summary><pre className="audit-json">{JSON.stringify({before:row.before,after:row.after},null,2)}</pre></details></td></tr>)}
  </tbody></table>{loading&&!rows.length?<div className="empty">جارٍ تحميل سجل العمليات…</div>:!rows.length?<div className="empty">لا توجد عمليات إدارية مسجلة بعد.</div>:null}</div>
 </>;
}
function Detail({item,onClose,onAction,busy}){
 const action=async(name,payload)=>{if(busy)return;await onAction(name,payload);};
 const shopId=item.shopId||item.id;
 const uid=item.uid||item.id;
 const reservationId=item.id;
 const isShop=['محل','اشتراك محل'].includes(item.kind);
 const isAccount=item.kind==='حساب';
 const isReservation=item.kind==='حجز';
 const suspended=item.platformStatus==='suspended';
 const changeShop=()=>{
  const name=window.prompt('اسم المحل',item.name||'');if(name===null)return;
  const city=window.prompt('المدينة',item.city||'');if(city===null)return;
  const phone=window.prompt('رقم الهاتف',item.phone||'');if(phone===null)return;
  action('adminUpdateShop',{shopId,name,city,phone});
 };
 const changeAccount=()=>{
  const displayName=window.prompt('اسم الحساب',item.displayName||'');if(displayName===null)return;
  const phoneNumber=window.prompt('رقم الهاتف بصيغة +213XXXXXXXXX',item.phoneNumber||'');if(phoneNumber===null)return;
  action('adminUpdateAccountProfile',{uid,displayName,phoneNumber});
 };
 const changeSubscription=()=>{
  const plan=window.prompt('الخطة: free أو monthly أو yearly',item.plan||item.subscriptionPlan||'free');if(plan===null)return;
  const status=window.prompt('الحالة: active أو trial أو expired أو cancelled',item.subscriptionStatus||'trial');if(status===null)return;
  const trialText=window.prompt('نهاية التجربة بصيغة YYYY-MM-DD (اتركه فارغاً إن لم توجد)',item.trialEndsAt?new Date(dateValue(item.trialEndsAt)).toISOString().slice(0,10):'');
  if(trialText===null)return;
  const endText=window.prompt('نهاية الاشتراك بصيغة YYYY-MM-DD (اتركه فارغاً إن لم توجد)',item.subscriptionEndsAt?new Date(dateValue(item.subscriptionEndsAt)).toISOString().slice(0,10):'');
  if(endText===null)return;
  const toMillis=v=>v?Date.parse(v+'T23:59:59.000Z'):null;
  action('adminUpdateSubscription',{shopId:item.id,plan,status,trialEndsAtMillis:toMillis(trialText),subscriptionEndsAtMillis:toMillis(endText)});
 };
 return <div className="detail-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget&&!busy)onClose();}}>
  <section className="detail-panel"><div className="detail-head"><div><small>تفاصيل وإجراءات آمنة</small><h2>{item.kind||'تفاصيل'}</h2></div><button className="icon-btn" onClick={onClose} disabled={busy}><X/></button></div>
   <div className="detail-list">{Object.entries(item).filter(([k])=>k!=='kind').map(([k,v])=><div key={k}><span>{k}</span><b>{k.toLowerCase().includes('date')||k.endsWith('At')||k.toLowerCase().includes('end')?fmtDate(v):display(v)}</b></div>)}</div>
   {(isShop)&&<div className="detail-actions"><b>إدارة المحل</b><button className="export" disabled={busy} onClick={changeShop}>تعديل البيانات</button><button className="export" disabled={busy} onClick={()=>action('adminUpdateShop',{shopId,status:'open'})}>فتح المحل</button><button className="export" disabled={busy} onClick={()=>action('adminUpdateShop',{shopId,status:'closed'})}>إغلاق المحل</button><button className="export" disabled={busy} onClick={()=>action('adminUpdateShop',{shopId,status:'suspended'})}>تعليق المحل</button></div>}
   {isAccount&&<div className="detail-actions"><b>إدارة الحساب</b><button className="export" disabled={busy} onClick={changeAccount}>تعديل الاسم والهاتف</button><button className="export" disabled={busy} onClick={()=>{if(window.confirm(suspended?'إعادة تفعيل هذا الحساب داخل BARBERLY؟':'تعليق هذا الحساب داخل BARBERLY؟ سيبقى تسجيل الدخول إلى Firebase متاحاً لكن ستُمنع بيانات المحل والطابور.'))action('adminSetAccountStatus',{uid,suspended:!suspended});}}>{suspended?'إعادة تفعيل الحساب':'تعليق الحساب'}</button></div>}
   {isReservation&&<div className="note"><ShieldCheck/><p>تغيير حالة الدور يحدّث الحجز والطابور والمرجع النشط معاً. لذلك يبقى هذا الإجراء داخل تطبيق الحلاق، ولا تسمح لوحة المالك المجانية بتعديل حالة الحجز مباشرة.</p></div>}
   {item.kind==='اشتراك محل'&&<div className="detail-actions"><b>إدارة الاشتراك</b><button className="export" disabled={busy} onClick={changeSubscription}>تعديل الخطة والفترة</button></div>}
   {busy&&<p className="detail-foot">جارٍ تنفيذ العملية وتحديث البيانات…</p>}
   {!busy&&<p className="detail-foot">تُحفظ العملية وسجلها في دفعة واحدة. السجل مخصص للمراجعة الداخلية وليس توقيعاً خادمياً مستقلاً.</p>}
  </section>
 </div>;
}
function SearchBox({value,onChange,placeholder='ابحث في السجلات…'}){return <div className="search"><Search size={18}/><input value={value} onChange={e=>onChange(e.target.value)} placeholder={placeholder}/></div>}
function Pill({value}){const good=['open','completed','barber','active'].includes(value);const bad=['closed','suspended','cancelled','skipped','expired'].includes(value);return <span className={'pill '+(good?'good':bad?'bad':'neutral')}>{label(value)}</span>}
function Info({icon:Icon,title,value,note}){return <article className="info-card"><Icon size={21}/><span>{title}</span><b>{value}</b><small>{note}</small></article>}
function Setup(){return <div className="login"><div className="setup"><div className="logo"><Scissors/> BARBERLY</div><h1>إعداد لوحة الإدارة</h1><p>سجّل تطبيق Web في Firebase ثم أضف إعداداته إلى ملف admin/.env. ستجد خطوات الإعداد في admin/README.md.</p></div></div>}
