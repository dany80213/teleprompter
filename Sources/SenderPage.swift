/// La pagina che vede chi invia il testo dal proprio telefono o computer.
enum SenderPage {
    static let html = #"""
    <!DOCTYPE html>
    <html lang="it"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
    <title>Invia al teleprompter</title>
    <link rel="icon" href="data:,">
    <style>
    :root { color-scheme: light dark; --bg:#fff; --fg:#111; --soft:#f0f0f2; --muted:#5f5f66; --accent:#0066d6; --bad:#c0261c; --good:#187a35 }
    @media (prefers-color-scheme: dark) { :root { --bg:#111113; --fg:#f4f4f5; --soft:#232327; --muted:#a3a3ab; --accent:#2f8bff; --bad:#ff7b70; --good:#5fd483 } }
    * { box-sizing: border-box }
    body { margin:0; background:var(--bg); color:var(--fg); font:17px/1.45 -apple-system, system-ui, sans-serif }
    form { max-width:640px; min-height:100dvh; margin:auto; display:flex; flex-direction:column; gap:12px;
      padding:20px max(18px, env(safe-area-inset-right)) max(18px, env(safe-area-inset-bottom)) max(18px, env(safe-area-inset-left)) }
    h1 { font-size:26px; line-height:1.2; margin:0 0 4px }
    input, textarea, button, .file { font:inherit; color:inherit; border:0; border-radius:12px; padding:14px 16px; width:100% }
    input, textarea { background:var(--soft) }
    textarea { flex:1; min-height:220px; resize:none }
    ::placeholder { color:var(--muted); opacity:1 }
    :focus-visible, .file:focus-within { outline:3px solid var(--accent); outline-offset:2px }
    .file { position:relative; text-align:center; color:var(--accent); font-weight:600; cursor:pointer; background:var(--soft) }
    .file input { position:absolute; inset:0; opacity:0; cursor:pointer }
    button { background:var(--accent); color:#fff; font-weight:600; cursor:pointer }
    button:disabled { opacity:.45; cursor:default }
    #status { margin:0; min-height:1.45em; text-align:center; color:var(--muted) }
    #status.bad { color:var(--bad) } #status.good { color:var(--good); font-weight:600 }
    </style></head><body>
    <form id="form">
      <h1>Invia al teleprompter</h1>
      <input id="title" placeholder="Titolo (facoltativo)" aria-label="Titolo, facoltativo" autocomplete="off">
      <textarea id="text" placeholder="Scrivi o incolla qui il testo" aria-label="Testo"></textarea>
      <label class="file">Scegli un file Word, PDF o testo
        <input id="file" type="file" accept=".docx,.pdf,.rtf,.txt,.md"></label>
      <button id="send" disabled>Invia</button>
      <p id="status" role="status"></p>
    </form>
    <script>
    const $ = id => document.getElementById(id), base = location.pathname.replace(/\/$/, '');
    // Lo stesso identificativo per tutta la pagina: un secondo invio corregge il testo, non lo duplica.
    const doc = Math.random().toString(36).slice(2) + Date.now().toString(36);
    let busy = false, sent = false;
    const say = (message, kind = '') => { $('status').textContent = message; $('status').className = kind; };
    const refresh = () => { $('send').disabled = busy || !$('text').value.trim(); $('send').textContent = sent ? 'Invia la correzione' : 'Invia'; };
    async function post(path, body) {
      busy = true; refresh();
      try {
        const abort = new AbortController(), timer = setTimeout(() => abort.abort(), 30000);
        let response;
        try { response = await fetch(base + path, { method: 'POST', body, signal: abort.signal }); }
        catch { throw new Error('L\'iPad non risponde. Controlla che la schermata Ricevi sia aperta e che siate sullo stesso Wi-Fi.'); }
        finally { clearTimeout(timer); }
        const result = await response.json();
        if (!response.ok) throw new Error(result.error);
        return result;
      } finally { busy = false; refresh(); }
    }
    for (const id of ['title', 'text']) $(id).addEventListener('input', () => { say(''); refresh(); });
    $('file').addEventListener('change', async event => {
      const file = event.target.files[0];
      event.target.value = '';
      if (!file) return;
      say('Leggo il file…');
      try {
        const result = await post('/file?name=' + encodeURIComponent(file.name), file);
        $('text').value = result.text;
        if (!$('title').value) $('title').value = result.title;
        say('File letto. Controlla il testo e tocca Invia.');
      } catch (error) { say(error.message, 'bad'); }
      refresh();
    });
    $('form').addEventListener('submit', async event => {
      event.preventDefault();
      if (busy || !$('text').value.trim()) return;
      say('Invio…');
      try {
        await post('/text', JSON.stringify({ doc, title: $('title').value, text: $('text').value }));
        sent = true; refresh();
        say('Arrivato sull\'iPad.', 'good');
      } catch (error) { say(error.message, 'bad'); }
    });
    </script></body></html>
    """#
}
