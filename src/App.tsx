import { useEffect, useMemo, useState, type FormEvent, type ReactNode } from "react";
import { Activity, ArrowUpRight, Bell, Check, ChevronDown, CircleHelp, Clock3, Copy, LayoutDashboard, LogOut, Menu, Plus, RadioTower, RefreshCw, Router, Search, ShieldCheck, Signal, X } from "lucide-react";
import { api, API, type Session } from "./api";

const fmt = (s?:string|null) => s ? new Date(s).toLocaleString() : "—";
const timeLeft = (s?:string|null) => {
  if (!s) return "—";
  const n = Math.max(0, new Date(s).getTime()-Date.now());
  return `${Math.floor(n/60000)}m ${Math.floor((n%60000)/1000)}s`;
};
function App() {
  const [token,setToken] = useState(localStorage.getItem("nb_admin_token"));
  const [email,setEmail] = useState("admin@example.com");
  const [password,setPassword] = useState("");
  const [sessions,setSessions] = useState<Session[]>([]);
  const [loading,setLoading] = useState(false);
  const [error,setError] = useState("");
  const [filter,setFilter] = useState("All");
  const [search,setSearch] = useState("");
  const [modal,setModal] = useState(false);
  const [customer,setCustomer] = useState("");
  const [note,setNote] = useState("");
  const [newCode,setNewCode] = useState("");
  const [copied,setCopied] = useState(false);
  const [mobileNav,setMobileNav] = useState(false);

  async function load() {
    if (!token) return;
    setLoading(true); setError("");
    try { const data=await api.sessions(); setSessions(data.sessions); }
    catch(e) { setError(e instanceof Error?e.message:"Could not load sessions"); }
    finally { setLoading(false); }
  }
  useEffect(()=>{ if(token) { void load(); const t=setInterval(()=>void load(),5000); return ()=>clearInterval(t); } },[token]);
  async function signIn(e:FormEvent) {
    e.preventDefault(); setError("");
    try { const r=await api.login(email,password); localStorage.setItem("nb_admin_token",r.token); setToken(r.token); }
    catch(e) { setError(e instanceof Error?e.message:"Sign in failed"); }
  }
  async function createSession(e:FormEvent) {
    e.preventDefault(); setError("");
    try { const r=await api.create(customer,note); setNewCode(r.code); setSessions(v=>[r.session,...v]); setCustomer("");setNote(""); }
    catch(e) { setError(e instanceof Error?e.message:"Could not create session"); }
  }
  async function openRouter(id:string) {
    setError("");
    try {
      const res = await api.open(id);
      window.open(`${API}${res.proxyUrl}`, "_blank", "noopener");
    } catch(e) {
      setError(e instanceof Error ? e.message : "Could not open router");
    }
  }
  async function endSession(id:string) {
    if(!confirm("End this support session immediately?")) return;
    try { await api.end(id); await load(); } catch(e) { setError(e instanceof Error ? e.message : "Could not end session"); }
  }
  const filtered=useMemo(()=>sessions.filter(s=>(filter==="All"||s.status===filter) && `${s.customer_username||""} ${s.note||""} ${s.id}`.toLowerCase().includes(search.toLowerCase())),[sessions,filter,search]);
  const active=sessions.filter(s=>s.status==="Active").length;
  const waiting=sessions.filter(s=>s.status==="Waiting").length;
  const today=sessions.filter(s=>new Date(s.created_at).toDateString()===new Date().toDateString()).length;

  if(!token) return <div className="login-shell"><div className="login-card"><div className="brand"><span className="brand-mark"><Router size={23}/></span><span>netbuddy<span className="brand-dot">.</span></span></div><div className="login-copy"><div className="eyebrow">SUPPORT CONSOLE</div><h1>Welcome back</h1><p>Sign in to manage customer router support sessions.</p></div><form onSubmit={signIn} className="form-stack"><label>Email address<input type="email" value={email} onChange={e=>setEmail(e.target.value)} required/></label><label>Password<input type="password" value={password} onChange={e=>setPassword(e.target.value)} required/></label>{error&&<div className="error">{error}</div>}<button className="primary full">Sign in <ArrowUpRight size={17}/></button></form><div className="login-foot"><ShieldCheck size={15}/> Secure technician access</div></div><div className="login-side"><div className="side-glow"/><div className="side-content"><div className="eyebrow light">REMOTE ROUTER SUPPORT</div><h2>Support every connection.<br/><em>From anywhere.</em></h2><p>A secure workspace for helping customers get back online.</p><div className="mini-status"><span className="pulse"/><span>Support platform ready</span><span className="mini-divider"/>Encrypted API</div></div><div className="side-bottom">NETBUDDY ROUTER SUPPORT <span>•</span> MVP 0.1</div></div></div>;

  return <div className="app-shell">
    <aside className={`sidebar ${mobileNav?"show":""}`}><div className="brand"><span className="brand-mark"><Router size={22}/></span><span>netbuddy<span className="brand-dot">.</span></span></div><div className="workspace"><div className="workspace-icon">NB</div><div><strong>Support Workspace</strong><small>ISP Operations</small></div><ChevronDown size={15}/></div><div className="nav-label">WORKSPACE</div><button className="nav-item selected"><LayoutDashboard size={18}/> Overview</button><button className="nav-item" onClick={()=>setFilter("All")}><RadioTower size={18}/> Support sessions <span className="nav-count">{sessions.length}</span></button><div className="nav-label nav-label-spaced">SYSTEM</div><div className="nav-item muted"><ShieldCheck size={18}/> Security & access</div><div className="sidebar-bottom"><div className="help-card"><div className="help-icon"><CircleHelp size={18}/></div><strong>Need a hand?</strong><p>Check the setup guide for help configuring your support server.</p><span>View documentation <ArrowUpRight size={13}/></span></div><div className="profile"><div className="avatar">AD</div><div className="profile-info"><strong>Administrator</strong><small>ISP Admin</small></div><button className="icon-btn" title="Sign out" onClick={()=>{localStorage.removeItem("nb_admin_token");setToken(null)}}><LogOut size={17}/></button></div></div></aside>
    {mobileNav&&<div className="scrim" onClick={()=>setMobileNav(false)}/>}
    <main className="main-area"><header className="topbar"><button className="icon-btn mobile-menu" onClick={()=>setMobileNav(!mobileNav)}><Menu size={20}/></button><div className="breadcrumbs">Workspace <span>/</span> <strong>Overview</strong></div><div className="top-actions"><span className="server-status"><span className="pulse"/> API connected</span><button className="icon-btn"><Bell size={18}/></button><div className="top-avatar">AD</div></div></header>
      <div className="content"><div className="page-heading"><div><div className="eyebrow">TUESDAY, {new Date().toLocaleDateString("en-US",{month:"long",day:"numeric",year:"numeric"}).toUpperCase()}</div><h1>Overview</h1><p>Monitor and manage your customer router support sessions.</p></div><button className="primary" onClick={()=>{setModal(true);setNewCode("");}}><Plus size={17}/> New session</button></div>
        {error&&<div className="alert-error"><span>{error}</span><button onClick={()=>setError("")}><X size={16}/></button></div>}
        <div className="stat-grid">
          <Stat icon={<RadioTower/>} label="Total sessions" value={sessions.length.toString()} hint="All time" tone="teal"/>
          <Stat icon={<Signal/>} label="Active sessions" value={active.toString()} hint="Currently connected" tone="green" trend="live"/>
          <Stat icon={<Clock3/>} label="Waiting for customer" value={waiting.toString()} hint="Code not redeemed" tone="amber"/>
          <Stat icon={<Activity/>} label="Created today" value={today.toString()} hint="Today's activity" tone="blue"/>
        </div>
        <section className="panel"><div className="panel-head"><div><h2>Support sessions</h2><p>Track customer connections and manage active support.</p></div><button className="outline-btn" onClick={()=>void load()}><RefreshCw size={15} className={loading?"spin":""}/> Refresh</button></div>
          <div className="table-tools"><div className="searchbox"><Search size={16}/><input placeholder="Search customer or note..." value={search} onChange={e=>setSearch(e.target.value)}/></div><div className="filter-tabs">{["All","Waiting","Active","Ended","Expired","Failed"].map(x=><button key={x} className={filter===x?"active":""} onClick={()=>setFilter(x)}>{x}</button>)}</div></div>
          <div className="table-wrap"><table><thead><tr><th>CUSTOMER / SESSION</th><th>STATUS</th><th>CREATED</th><th>TIME REMAINING</th><th>TECHNICIAN</th><th></th></tr></thead><tbody>
            {filtered.map(s=><tr key={s.id}><td><div className="customer-cell"><div className="customer-avatar">{(s.customer_username||"CU").slice(0,2).toUpperCase()}</div><div><strong>{s.customer_username||"Customer not specified"}</strong><small>{s.gateway_ip?`Gateway: ${s.gateway_ip}${s.note?` · ${s.note}`:""}`:(s.note||`ID: ${s.id.slice(0,8)}…`)}</small></div></div></td><td><Status status={s.status}/></td><td>{fmt(s.created_at)}</td><td><span className="time-cell">{s.status==="Waiting"?timeLeft(s.code_expires_at):s.status==="Active"?timeLeft(s.expires_at):"—"}</span></td><td>{s.technician_email||"Administrator"}</td><td>{s.status==="Active"?<div style={{display:"flex",gap:"8px",justifyContent:"flex-end"}}><button className="table-action" onClick={()=>void openRouter(s.id)}>Open Router</button><button className="table-action danger" onClick={()=>void endSession(s.id)}>End</button></div>:s.status==="Waiting"?<button className="table-action danger" onClick={()=>void endSession(s.id)}>End</button>:<span className="muted-dash">—</span>}</td></tr>)}
            {!filtered.length&&<tr><td colSpan={6}><div className="empty"><div className="empty-icon"><RadioTower size={22}/></div><strong>{search||filter!=="All"?"No matching sessions":"No support sessions yet"}</strong><p>{search||filter!=="All"?"Try changing your search or filter.":"Create a session to generate a one-time customer support code."}</p>{!search&&filter==="All"&&<button className="outline-btn" onClick={()=>setModal(true)}><Plus size={15}/> Create first session</button>}</div></td></tr>}
          </tbody></table></div><div className="table-foot"><span>Showing <strong>{filtered.length}</strong> of <strong>{sessions.length}</strong> sessions</span><span>Auto-refreshes every 5 seconds</span></div>
        </section>
        <div className="notice"><div className="notice-icon"><ShieldCheck size={19}/></div><div><strong>Authenticated router relay</strong><p>Sessions enforce explicit customer consent, private gateway binding (ports 80/443 only), and immediate revocation on end or expiry.</p></div><span className="notice-tag">RELAY ENABLED</span></div>
        <footer>© {new Date().getFullYear()} NetBuddy <span>•</span> Router Support Console <span>•</span> MVP 0.1.0</footer>
      </div>
    </main>
    {modal&&<div className="modal-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget)setModal(false)}}><div className="modal"><div className="modal-head"><div><div className="eyebrow">CUSTOMER ASSISTANCE</div><h2>{newCode?"Session created":"Create support session"}</h2></div><button className="icon-btn" onClick={()=>setModal(false)}><X size={19}/></button></div>
      {newCode?<div className="code-result"><div className="success-mark"><Check size={22}/></div><h3>Share this support code</h3><p>Ask the customer to enter this code in the NetBuddy Android app. It expires in 10 minutes.</p><div className="code-box"><span>{newCode}</span><button className="outline-btn" onClick={()=>{void navigator.clipboard.writeText(newCode);setCopied(true);setTimeout(()=>setCopied(false),1800)}}>{copied?<Check size={15}/>:<Copy size={15}/>} {copied?"Copied":"Copy code"}</button></div><div className="code-warning"><Clock3 size={15}/> One-time code · Valid for 10 minutes</div><button className="primary full" onClick={()=>{setModal(false);void load()}}>Done</button></div>:<form onSubmit={createSession} className="form-stack"><p className="modal-description">Generate a secure, single-use code for a customer who needs router assistance.</p><label>Customer username <span className="optional">OPTIONAL</span><input value={customer} onChange={e=>setCustomer(e.target.value)} placeholder="e.g. customer_1024"/></label><label>Support note <span className="optional">OPTIONAL</span><textarea value={note} onChange={e=>setNote(e.target.value)} placeholder="Briefly describe the issue..." rows={3}/></label><div className="session-info"><ShieldCheck size={17}/><span>Code valid for <strong>10 minutes</strong>. Once connected, support lasts up to <strong>30 minutes</strong>.</span></div><div className="modal-actions"><button type="button" className="outline-btn" onClick={()=>setModal(false)}>Cancel</button><button className="primary"><Plus size={16}/> Generate code</button></div></form>}
    </div></div>}
  </div>;
}
function Stat({icon,label,value,hint,tone,trend}:{icon:ReactNode;label:string;value:string;hint:string;tone:string;trend?:string}) { return <div className="stat-card"><div className="stat-top"><span>{label}</span><span className={`stat-icon ${tone}`}>{icon}</span></div><div className="stat-value">{value}</div><div className="stat-hint">{trend&&<span className="live-dot"/>}{hint}</div></div> }
function Status({status}:{status:Session["status"]}) { return <span className={`status status-${status.toLowerCase()}`}><i/>{status}</span> }
export default App;
