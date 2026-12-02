const sb=window.supabase.createClient(window.MEDSTOCK_SUPABASE_URL,window.MEDSTOCK_SUPABASE_PUBLISHABLE_KEY);
const $=s=>document.querySelector(s);let user=null,selectedPharmacy=null,catalog=[],cart=[],pendingRequestKey=null;
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const money=n=>'₹'+Number(n||0).toFixed(2);
function msg(t){$('#authMessage').textContent=t}
async function start(){const {data:{session}}=await sb.auth.getSession();if(session){user=session.user;showCustomer()}else{$('#authPanel').classList.remove('hidden')}sb.auth.onAuthStateChange((_e,s)=>{if(s){user=s.user;showCustomer()}})}
$('#authForm').onsubmit=async e=>{e.preventDefault();msg('Sending sign-in link…');const {error}=await sb.auth.signInWithOtp({email:$('#email').value.trim(),options:{emailRedirectTo:location.href}});msg(error?error.message:'Check your email and open the secure sign-in link on this device.')};
async function showCustomer(){$('#authPanel').classList.add('hidden');$('#customerApp').classList.remove('hidden');await loadPharmacies();await loadOrders()}
async function loadPharmacies(){const {data,error}=await sb.rpc('public_pharmacy_directory');$('#pharmacyList').innerHTML=error?'<p class="portal-error">Could not load pharmacies: '+esc(error.message)+'</p>':data.length?data.map(p=>'<article class="portal-card"><h3>'+esc(p.pharmacy_name)+'</h3><p>'+esc(p.address||'Address not listed')+'</p><span class="portal-status">'+(p.delivery_enabled?'Home delivery and pickup':'Store pickup only')+'</span><br><button class="primary" data-pharmacy="'+p.pharmacy_id+'">Browse medicines</button></article>').join(''):'<p class="empty">No pharmacies have enabled public customer ordering yet.</p>';document.querySelectorAll('[data-pharmacy]').forEach(b=>b.onclick=()=>openShop(data.find(p=>p.pharmacy_id===b.dataset.pharmacy)))}
async function openShop(p){selectedPharmacy=p;$('#shopPanel').classList.remove('hidden');$('#shopTitle').textContent=p.pharmacy_name+' · Medicine catalogue';$('#fulfilment').querySelector('option[value="delivery"]').disabled=!p.delivery_enabled;$('#fulfilment').value=p.delivery_enabled?'delivery':'pickup';$('#deliveryAddress').required=p.delivery_enabled;await searchCatalog()}
async function searchCatalog(){if(!selectedPharmacy)return;const {data,error}=await sb.rpc('public_pharmacy_catalog',{p_pharmacy_id:selectedPharmacy.pharmacy_id,p_search:$('#catalogSearch').value.trim()||null});catalog=data||[];$('#catalogList').innerHTML=error?'<p class="portal-error">'+esc(error.message)+'</p>':catalog.length?catalog.map(m=>'<article class="portal-card"><h3>'+esc(m.medicine_name)+'</h3><p>'+esc(m.brand_name||m.category||'Medicine')+'</p><b>'+money(m.selling_price)+'</b><br><button class="outline" data-add="'+m.medicine_id+'">Add to order</button></article>').join(''):'<p class="empty">No matching in-stock medicines are listed.</p>';document.querySelectorAll('[data-add]').forEach(b=>b.onclick=()=>addItem(b.dataset.add))}
function addItem(id){const m=catalog.find(x=>x.medicine_id===id);if(!m)return;const row=cart.find(x=>x.medicine_id===id);if(row)row.quantity++;else cart.push({medicine_id:id,medicine_name:m.medicine_name,quantity:1,price:Number(m.selling_price)});renderCart()}
function renderCart(){$('#cartList').innerHTML=cart.length?cart.map(x=>'<div class="portal-row"><span>'+esc(x.medicine_name)+' × '+x.quantity+'</span><b>'+money(x.price*x.quantity)+'</b></div>').join(''):'<p class="empty">No items selected.</p>'}
$('#searchCatalog').onclick=searchCatalog;$('#catalogSearch').onkeydown=e=>{if(e.key==='Enter'){e.preventDefault();searchCatalog()}};$('#fulfilment').onchange=()=>$('#deliveryAddress').required=$('#fulfilment').value==='delivery';
$('#placeOrder').onclick=async()=>{
 if(!selectedPharmacy||!cart.length)return alert('Choose a pharmacy and add at least one item.');
 const name=$('#customerName').value.trim(),phone=$('#customerPhone').value.trim(),address=$('#deliveryAddress').value.trim(),type=$('#fulfilment').value;
 if(!name)return alert('Enter your name.');
 if(type==='delivery'&&!address)return alert('Enter your delivery address.');
 const button=$('#placeOrder');button.disabled=true;button.textContent='Submitting securely…';
 try{
  pendingRequestKey=pendingRequestKey||crypto.randomUUID();
  const {data,error}=await sb.rpc('create_customer_order',{
   p_pharmacy_id:selectedPharmacy.pharmacy_id,
   p_customer_name:name,
   p_customer_phone:phone||null,
   p_delivery_address:address||null,
   p_fulfilment_type:type,
   p_items:cart.map(x=>({medicine_id:x.medicine_id,quantity:x.quantity})),
   p_request_key:pendingRequestKey
  });
  if(error)throw error;
  const made=Array.isArray(data)?data[0]:data;
  if(!made?.order_id||!made?.order_number)throw new Error('The pharmacy did not return an order confirmation. Refresh your order history before retrying.');
  pendingRequestKey=null;cart=[];renderCart();
  alert('Order request '+made.order_number+' sent to '+selectedPharmacy.pharmacy_name+'.');
  await loadOrders();
 }catch(error){alert(error.message||'Could not submit the order.');}
 finally{button.disabled=false;button.textContent='Place order request';}
};
async function loadOrders(){const {data,error}=await sb.rpc('customer_my_orders');$('#myOrders').innerHTML=error?'<p class="portal-error">'+esc(error.message)+'</p>':data.length?data.map(o=>'<article class="portal-card"><h3>'+esc(o.order_number)+'</h3><span class="portal-status">'+esc(o.order_status)+'</span><p>'+esc(o.fulfilment_type)+' · '+new Date(o.created_at).toLocaleString()+'</p><div id="track-'+o.order_id+'"></div><button class="outline" data-track="'+o.order_id+'">Refresh delivery status</button></article>').join(''):'<p class="empty">No orders yet.</p>';document.querySelectorAll('[data-track]').forEach(b=>b.onclick=()=>track(b.dataset.track))}
async function track(id){const {data,error}=await sb.rpc('customer_delivery_tracking',{p_order_id:id});const el=$('#track-'+id);if(error)el.textContent=error.message;else if(!data?.length)el.textContent='No active driver location is being shared for this order.';else{const d=data[0];el.innerHTML='<p>Delivery: '+esc(d.delivery_status)+' · Location updated '+new Date(d.location_recorded_at).toLocaleTimeString()+'</p><a target="_blank" rel="noopener" href="https://www.openstreetmap.org/?mlat='+d.latitude+'&mlon='+d.longitude+'#map=16/'+d.latitude+'/'+d.longitude+'">View last shared location</a>'}}
$('#refreshPharmacies').onclick=loadPharmacies;start();