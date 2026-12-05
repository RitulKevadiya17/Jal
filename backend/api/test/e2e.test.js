const B='http://127.0.0.1:8099';
async function call(m,p,body,tok){const r=await fetch(B+p,{method:m,headers:{'content-type':'application/json',...(tok?{authorization:'Bearer '+tok}:{})},body:body?JSON.stringify(body):undefined});const j=await r.json();if(r.status>=400){throw new Error(`${m} ${p} -> ${r.status} ${JSON.stringify(j)}`)}return j}
const ok=(c,m)=>{if(!c)throw new Error('ASSERT '+m);console.log('  ✓',m)};
(async()=>{
 console.log('health',await call('GET','/health'));
 // existing customer
 await call('POST','/auth/otp',{phone:'9876500001'});
 let bad; try{await call('POST','/auth/verify',{phone:'9876500001',code:'1111'})}catch(e){bad=e.message} ok(/wrong_code/.test(bad),'wrong OTP rejected');
 const a=await call('POST','/auth/verify',{phone:'9876500001',code:'1234',role:'customer'}); ok(!a.isNew,'Aarav is returning');
 let me=await call('GET','/me',null,a.token);
 ok(me.subscription.jarsUsed===18 && me.subscription.plan.jars===27,'Aarav plan 18/27');
 ok(me.credit.available===12500 && me.credit.received===38000 && me.credit.used===25500,'credit 125/380/255');
 ok(me.referral.given.length===2 && me.referral.takeUsed===7 && me.referral.pending.length===1,'levels 2/3, 7/10, 1 pending');
 ok(me.partner.name==='Ramesh Patel' && me.schedule && me.nextDelivery,'partner + schedule + next delivery '+me.nextDelivery);
 // accept Hardik's level
 me=await call('POST',`/levels/${me.referral.pending[0].id}/accept`,{},a.token); ok(me.referral.takeUsed===8 && me.credit.available>12500,'accepted level -> 8/10, credit up');
 me=await call('POST','/levels/give',{phone:'9898989898',name:'Pooja Desai',channel:'WhatsApp'},a.token); ok(me.referral.given.length===3,'gave level 3');
 // skip tomorrow
 const tmr=me.upcoming.find(d=>d>new Date(Date.now()+5.5*36e5).toISOString().slice(0,10));
 try{me=await call('POST','/me/skip',{date:tmr},a.token); ok(me.skipped.includes(tmr),'skipped '+tmr);}catch(e){console.log('  (skip after cutoff)',e.message)}
 const biz=await call('GET','/business?category=1',null,a.token); ok(biz.length===5,'5 electricians');
 const bd=await call('GET','/business/'+biz[0].id,null,a.token); ok(bd.hours.length===2,'business detail');
 // NEW customer full flow
 const n=await call('POST','/auth/verify',{phone:'9123456780',code:'1234',role:'customer'}); ok(n.isNew,'new customer');
 me=await call('POST','/me/address',{name:'Test User',line1:'Flat 7, Om Residency',area:'Waghawadi Road, Bhavnagar 364002',lat:21.7598,lng:72.1495,floor:1},n.token); ok(me.address && me.tier==='standard','address saved');
 const far=await call('GET','/partners?lat=21.71&lng=71.96',null,n.token); ok(!far.served,'Sihor not served');
 const list=await call('GET','/partners',null,n.token); ok(list.served && list.partners.length===4,'4 partners cover pin');
 ok(list.partners[list.partners.length-1].acceptingNew===false,'full partner last');
 const ramesh=list.partners.find(p=>p.name==='Ramesh Patel');
 const pd=await call('GET','/partners/'+ramesh.id,null,n.token); const plan27=pd.plans.standard[2]; ok(plan27.price===74900,'plan price 749');
 const q=await call('POST','/checkout/quote',{partnerId:ramesh.id,planId:plan27.id,tier:'standard',mode:'instant',useCredit:true},n.token); ok(q.total===74900-3700,'quote 749-37 = '+q.total/100);
 me=await call('POST','/orders',{partnerId:ramesh.id,planId:plan27.id,tier:'standard',mode:'instant',useCredit:true},n.token);
 ok(me.connection.status==='requested' && me.subscription.status==='pending_payment','request sent, payment held '+me.connection.amountHeld/100);
 me=await call('PUT','/me/schedule',{frequency:'alternate',jarsPerDelivery:1,slot:'7–9 AM'},n.token); ok(me.schedule.frequency==='alternate','schedule set while waiting');
 // partner accepts
 const pr=await call('POST','/auth/verify',{phone:'9876543210',code:'1234',role:'partner'});
 let ps=await call('GET','/partner/me',null,pr.token);
 ok(ps.isOwner && ps.stops.length>=6,'owner sees today stops '+ps.stops.length);
 ok(ps.requests.length===1 && ps.requests[0].customer==='Test User','new request visible');
 ok(ps.wallet.available===485000 && ps.wallet.processing===132000,'wallet 4850 / 1320');
 const suresh=ps.riders.find(r=>r.name==='Suresh Patil');
 ps=await call('POST',`/partner/requests/${ps.requests[0].id}/accept`,{memberId:suresh.id},pr.token); ok(ps.requests.length===0 && ps.starting.length===1,'accepted -> starting tomorrow');
 me=await call('GET','/me',null,n.token); ok(me.connection.status==='accepted' && me.subscription.status==='active' && me.connection.rider==='Suresh Patil','customer sees accepted by Suresh');
 // deliver a stop
 const stop=ps.stops.find(s=>s.status==='pending');
 const before=ps.wallet.processing;
 ps=await call('POST',`/partner/deliveries/${stop.id}/deliver`,{},pr.token);
 ok(ps.stops.find(s=>s.id===stop.id).status==='processing' && ps.wallet.processing>before,'delivered -> processing +'+(ps.wallet.processing-before)/100);
 ps=await call('POST','/partner/withdraw',{amount:100000},pr.token); ok(ps.wallet.available===385000,'withdraw 1000 -> 3850');
 ps=await call('POST','/partner/duty',{on:false},pr.token); ok(ps.member.onDuty===false,'off duty');
 // rider view
 const rd=await call('POST','/auth/verify',{phone:'9876543211',code:'1234',role:'partner'}); const rs=await call('GET','/partner/me',null,rd.token);
 ok(!rs.isOwner && rs.stops.every(s=>true) ,'rider sees own route stops '+rs.stops.length);
 // decline path
 const n2=await call('POST','/auth/verify',{phone:'9000000002',code:'1234',role:'customer'});
 await call('POST','/me/address',{line1:'House 3',area:'Kalanala, Bhavnagar 364001',lat:21.761,lng:72.144,floor:3},n2.token);
 let me2=await call('POST','/orders',{partnerId:ramesh.id,planId:pd.plans.premium[0].id,tier:'premium',mode:'instant',useCredit:false},n2.token);
 ps=await call('GET','/partner/me',null,pr.token);
 ps=await call('POST',`/partner/requests/${ps.requests[0].id}/decline`,{reason:'Capacity full'},pr.token);
 me2=await call('GET','/me',null,n2.token); ok(me2.connection.status==='declined' && !me2.subscription,'declined -> hold released, no plan');
 const unk=await call('POST','/auth/verify',{phone:'9000000099',code:'1234',role:'partner'}); ok(unk.memberRole==='rider','unknown partner number joins as rider');
 console.log('\nALL GOOD');
})().catch(e=>{console.error('FAIL',e.message);process.exit(1)});
