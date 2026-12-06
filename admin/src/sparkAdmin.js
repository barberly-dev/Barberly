import { collection, deleteField, doc, runTransaction, serverTimestamp, Timestamp } from 'firebase/firestore';

const terminal = new Set(['completed','cancelled','skipped']);
const transitions = {
  waiting: new Set(['called','cancelled','skipped']),
  called: new Set(['serving','cancelled','skipped']),
  serving: new Set(['completed']),
};
const auditRef = db => doc(collection(db,'adminAuditLogs'));
const audit = (actorUid,action,targetType,targetId,before,after) => ({
  actorUid,action,targetType,targetId,before,after,createdAt:serverTimestamp(),
});

export async function runSparkAdminAction(db,actorUid,name,payload) {
  if (!db || !actorUid) throw new Error('جلسة المالك غير متاحة.');
  if (name === 'adminUpdateShop') {
    const ref=doc(db,'shops',payload.shopId), log=auditRef(db);
    await runTransaction(db,async tx=>{
      const snap=await tx.get(ref); if(!snap.exists()) throw new Error('المحل غير موجود.');
      const old=snap.data(), patch={};
      for(const key of ['name','city','phone','status','averageServiceMinutes']) if(payload[key]!==undefined) patch[key]=payload[key];
      if(!Object.keys(patch).length) throw new Error('لا توجد تغييرات لحفظها.');
      if(patch.status && !['open','closed','suspended'].includes(patch.status)) throw new Error('حالة المحل غير صالحة.');
      if(patch.name!==undefined && (typeof patch.name!=='string'||patch.name.trim().length<2||patch.name.trim().length>80)) throw new Error('اسم المحل غير صالح.');
      if(patch.city!==undefined && (typeof patch.city!=='string'||patch.city.trim().length>80)) throw new Error('المدينة غير صالحة.');
      if(patch.phone!==undefined && (typeof patch.phone!=='string'||patch.phone.trim().length>24)) throw new Error('رقم الهاتف غير صالح.');
      if(patch.averageServiceMinutes!==undefined && (!Number.isInteger(patch.averageServiceMinutes)||patch.averageServiceMinutes<5||patch.averageServiceMinutes>120)) throw new Error('متوسط الخدمة يجب أن يكون بين 5 و120 دقيقة.');
      for(const key of ['name','city','phone']) if(typeof patch[key]==='string') patch[key]=patch[key].trim();
      patch.updatedAt=serverTimestamp(); patch.updatedBy=actorUid;
      const before=Object.fromEntries(Object.keys(patch).filter(k=>k in old).map(k=>[k,old[k]]));
      const after={...patch}; delete after.updatedAt;
      tx.update(ref,patch); tx.set(log,audit(actorUid,'shop.update','shop',payload.shopId,before,after));
    }); return;
  }
  if(name==='adminUpdateAccountProfile'||name==='adminSetAccountStatus') {
    const uid=payload.uid; if(!uid||uid===actorUid) throw new Error('لا يمكن تعديل أو تعليق حساب المالك الحالي.');
    const ref=doc(db,'profiles',uid), log=auditRef(db);
    await runTransaction(db,async tx=>{
      const snap=await tx.get(ref); if(!snap.exists()) throw new Error('ملف الحساب غير موجود.');
      const old=snap.data(); let patch,action,after;
      if(name==='adminUpdateAccountProfile') {
        const displayName=String(payload.displayName??'').trim(), phoneNumber=String(payload.phoneNumber??'').trim();
        if(displayName.length<2||!/^[+]213[0-9]{9}$/.test(phoneNumber)) throw new Error('تحقق من الاسم ورقم الهاتف.');
        patch={displayName,phoneNumber,updatedAt:serverTimestamp()}; action='account.profile.update'; after={displayName,phoneNumber};
      } else {
        const suspended=payload.suspended; if(typeof suspended!=='boolean') throw new Error('حالة التعليق غير صالحة.');
        patch={platformStatus:suspended?'suspended':'active',platformStatusUpdatedAt:serverTimestamp(),updatedAt:serverTimestamp(),suspendedAt:suspended?serverTimestamp():deleteField(),suspendedBy:suspended?actorUid:deleteField()};
        action=suspended?'account.suspend':'account.reactivate'; after={platformStatus:suspended?'suspended':'active'};
      }
      const before={}; for(const key of Object.keys(after)) before[key]=old[key]??null;
      tx.update(ref,patch); tx.set(log,audit(actorUid,action,'profile',uid,before,after));
    }); return;
  }
  if(name==='adminUpdateSubscription') {
    const ref=doc(db,'shops',payload.shopId), log=auditRef(db), plan=payload.plan, status=payload.status;
    if(!['free','monthly','yearly'].includes(plan)||!['active','trial','expired','cancelled'].includes(status)) throw new Error('الخطة أو حالة الاشتراك غير صالحة.');
    const trial=payload.trialEndsAtMillis==null?null:Timestamp.fromMillis(payload.trialEndsAtMillis);
    const end=payload.subscriptionEndsAtMillis==null?null:Timestamp.fromMillis(payload.subscriptionEndsAtMillis);
    if(status==='trial'&&!trial) throw new Error('حدد تاريخ نهاية الفترة التجريبية.');
    if(status==='active'&&plan!=='free'&&!end) throw new Error('حدد تاريخ نهاية الاشتراك.');
    await runTransaction(db,async tx=>{
      const snap=await tx.get(ref); if(!snap.exists()) throw new Error('المحل غير موجود.');
      const old=snap.data(), before={plan:old.plan??old.subscriptionPlan??null,subscriptionStatus:old.subscriptionStatus??null,trialEndsAt:old.trialEndsAt??null,subscriptionEndsAt:old.subscriptionEndsAt??null};
      const patch={plan,subscriptionPlan:plan,subscriptionStatus:status,trialEndsAt:trial??deleteField(),subscriptionEndsAt:end??deleteField(),subscriptionUpdatedAt:serverTimestamp(),subscriptionUpdatedBy:actorUid};
      tx.update(ref,patch); tx.set(log,audit(actorUid,'subscription.update','shop',payload.shopId,before,{plan,subscriptionStatus:status,trialEndsAtMillis:trial?.toMillis()??null,subscriptionEndsAtMillis:end?.toMillis()??null}));
    }); return;
  }
  if(name==='adminTransitionReservation') {
    const {shopId,reservationId,status}=payload, shop=doc(db,'shops',shopId);
    const reservation=doc(shop,'reservations',reservationId), meta=doc(shop,'meta','queue');
    const publicQueue=doc(shop,'publicQueue',reservationId), log=auditRef(db);
    await runTransaction(db,async tx=>{
      const [rs,ms]=await Promise.all([tx.get(reservation),tx.get(meta)]);
      if(!rs.exists()||!ms.exists()) throw new Error('الحجز أو عداد الطابور غير موجود.');
      const old=rs.data(); if(!transitions[old.status]?.has(status)) throw new Error('انتقال حالة الحجز غير مسموح.');
      const isTerminal=terminal.has(status); let activeRef=null;
      if(isTerminal&&old.customerId) {
        activeRef=doc(db,'activeReservations',old.customerId); const activeSnap=await tx.get(activeRef), active=activeSnap.data();
        if(!activeSnap.exists()||active.shopId!==shopId||active.reservationId!==reservationId||active.customerId!==old.customerId) throw new Error('مرجع الحجز النشط غير متطابق؛ لم يتم تغيير الطابور.');
      }
      const count=ms.data().activeCount;
      if(isTerminal&&(!Number.isInteger(count)||count<1)) throw new Error('عداد الأدوار النشطة غير صالح.');
      tx.update(reservation,{status,updatedAt:serverTimestamp(),updatedBy:actorUid,...(status==='called'?{calledAt:serverTimestamp()}:{}),...(status==='serving'?{startedAt:serverTimestamp()}:{}),...(status==='completed'?{completedAt:serverTimestamp()}:{})});
      if(isTerminal) {
        tx.delete(publicQueue); if(activeRef) tx.delete(activeRef);
        tx.update(meta,{activeCount:count-1,lastTransitionReservationId:reservationId,updatedAt:serverTimestamp()});
      } else tx.set(publicQueue,{queueNumber:old.queueNumber,status,updatedAt:serverTimestamp()});
      tx.set(log,audit(actorUid,'reservation.transition','reservation',reservationId,{shopId,status:old.status,queueNumber:old.queueNumber},{shopId,status,queueNumber:old.queueNumber}));
    }); return;
  }
  throw new Error('هذه العملية الإدارية غير مدعومة.');
}
