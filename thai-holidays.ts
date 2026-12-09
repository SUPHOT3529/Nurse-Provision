// thai-holidays: ดึงปฏิทินวันหยุดไทย (Google Calendar สาธารณะ) → JSON สำหรับระบบจัดตารางเวรพยาบาล
const ICS = 'https://calendar.google.com/calendar/ical/th.th%23holiday%40group.v.calendar.google.com/public/basic.ics';
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS' };
const un = (s: string) => s.replace(/\\n/gi, ' ').replace(/\\([,;\\])/g, '$1').trim();
Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  try {
    const r = await fetch(ICS, { headers: { 'Accept-Language': 'th' } });
    if (!r.ok) throw new Error('ics ' + r.status);
    const raw = (await r.text()).replace(/\r\n[ \t]/g, '').replace(/\n[ \t]/g, '');
    const y0 = new Date().getFullYear() - 1, ev: { date: string; name: string; desc: string; pub: boolean }[] = [];
    for (const b of raw.split('BEGIN:VEVENT').slice(1)) {
      const g = (k: string) => { const m = b.match(new RegExp('^' + k + '(?:;[^:\\r\\n]*)?:(.*)$', 'm')); return m ? un(m[1].replace(/\r$/, '')) : ''; };
      const ds = g('DTSTART').slice(0, 8); if (!/^\d{8}$/.test(ds) || +ds.slice(0, 4) < y0) continue;
      const desc = g('DESCRIPTION'), name = g('SUMMARY');
      ev.push({ date: `${ds.slice(0, 4)}-${ds.slice(4, 6)}-${ds.slice(6, 8)}`, name, desc: desc.slice(0, 60), pub: /นักขัตฤกษ์|วันหยุดราชการ|public holiday/i.test(desc) });
    }
    ev.sort((a, b) => a.date.localeCompare(b.date));
    return new Response(JSON.stringify({ ok: true, at: new Date().toISOString(), n: ev.length, events: ev }), { headers: { ...CORS, 'Content-Type': 'application/json' } });
  } catch (e) {
    return new Response(JSON.stringify({ ok: false, error: String(e) }), { status: 502, headers: { ...CORS, 'Content-Type': 'application/json' } });
  }
});
