const API = import.meta.env.VITE_API_BASE || "";
export type Session = {
  id: string; status: "Waiting"|"Active"|"Ended"|"Expired"|"Failed";
  customer_username?: string|null; note?: string|null; created_at: string;
  code_expires_at?: string; activated_at?: string|null; expires_at?: string|null;
  technician_email?: string; end_reason?: string|null; gateway_ip?: string|null;
};
const token = () => localStorage.getItem("nb_admin_token");
async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const res = await fetch(`${API}${path}`, { ...init, headers: {
    "Content-Type": "application/json", ...(token()?{Authorization:`Bearer ${token()}`}:{})
  , ...init.headers } });
  const data = await res.json().catch(()=>({error:"Unexpected server response"}));
  if (!res.ok) throw new Error(data.error || `Request failed (${res.status})`);
  return data as T;
}
export const api = {
  login: (email:string,password:string) => request<{token:string;admin:{email:string}}>("/api/auth/login",{method:"POST",body:JSON.stringify({email,password})}),
  sessions: () => request<{sessions:Session[]}>("/api/admin/sessions"),
  create: (customerUsername:string,note:string) => request<{session:Session;code:string}>("/api/admin/sessions",{method:"POST",body:JSON.stringify({customerUsername,note})}),
  open: (id:string) => request<{ok:boolean;gatewayIp:string;proxyUrl:string}>(`/api/admin/sessions/${id}/open`,{method:"POST"}),
  end: (id:string) => request<{ok:boolean}>(`/api/admin/sessions/${id}/end`,{method:"POST"})
};
export { API };
