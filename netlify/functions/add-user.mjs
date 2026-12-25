// Runs on Netlify's server, so the secret key never reaches the browser
const URL_BASE = 'https://zasnkekpjdtmanlluzmo.supabase.co';
const PUBLIC_KEY = 'sb_publishable_2ZTWG05eF6mri_t2choPMg_pAIKJUxG';

export default async req => {
  const reply = (error, status = 200) => Response.json({ error }, { status });
  const SECRET = process.env.SUPABASE_SECRET_KEY;
  if (req.method !== 'POST') return reply('Method not allowed', 405);
  if (!SECRET) return reply('SUPABASE_SECRET_KEY is not set in Netlify', 500);

  // Confirm the caller is a signed-in admin
  const mine = { apikey: PUBLIC_KEY, Authorization: req.headers.get('authorization') || '' };
  const who = await fetch(`${URL_BASE}/auth/v1/user`, { headers: mine });
  if (!who.ok) return reply('Please sign in again', 401);
  const { id } = await who.json();
  const prof = await fetch(`${URL_BASE}/rest/v1/profiles?id=eq.${id}&select=role`, { headers: mine });
  if (!prof.ok || (await prof.json())[0]?.role !== 'admin') return reply('Only an admin can add users', 403);

  const { full_name, email, password, role } = await req.json();
  if (!full_name || !email || !password || !['player', 'captain', 'admin'].includes(role)) return reply('Fill in every field', 400);

  const admin = { apikey: SECRET, Authorization: `Bearer ${SECRET}`, 'Content-Type': 'application/json' };
  const made = await fetch(`${URL_BASE}/auth/v1/admin/users`, { method: 'POST', headers: admin, body: JSON.stringify({ email, password, email_confirm: true }) });
  const user = await made.json();
  if (!made.ok) return reply(user.msg || user.message || 'Could not create the user', 400);

  const set = await fetch(`${URL_BASE}/rest/v1/profiles?id=eq.${user.id}`, { method: 'PATCH', headers: admin, body: JSON.stringify({ full_name, role }) });
  if (!set.ok) return reply('Account created, but its name and role were not set. Run the grant SQL.', 500);
  return reply(null);
};
