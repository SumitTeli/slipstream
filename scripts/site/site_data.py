import json, html
BASE='https://sumitteli.github.io/slipstream'
REPO='https://github.com/SumitTeli/slipstream'
INSTALL='curl -fsSL https://raw.githubusercontent.com/SumitTeli/slipstream/main/scripts/install.sh | bash'
APP = {"@context": "https://schema.org", "@type": "SoftwareApplication", "name": "Slipstream",
       "applicationCategory": "UtilitiesApplication", "operatingSystem": "macOS 26 (Apple silicon)",
       "description": "Free, open-source Mac app you talk to. Hold a key, say what you want, and it clicks, types, opens apps and finds files using the AI you choose. Speech is turned into text on the Mac.",
       "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
       "license": "https://opensource.org/licenses/MIT", "url": BASE + '/', "downloadUrl": REPO + '/releases',
       "codeRepository": REPO, "image": BASE + '/assets/og.jpg'}

FAQ = [
 ("Is Slipstream free?", "Yes. Slipstream is free and open source under the MIT license. You pay only for the AI model you choose, or nothing if you run a model on your own Mac with Ollama or LM Studio."),
 ("Does my voice leave my Mac?", "No. Speech is turned into text on the Mac with Apple's on-device speech recognition. The sound is never sent anywhere."),
 ("Which AI models does it work with?", "Claude, OpenAI, Gemini, Groq, OpenRouter, DeepSeek, Ollama or LM Studio on your own Mac, any compatible server, or your ChatGPT plan through Codex."),
 ("Do I need an API key?", "Not with Ollama or LM Studio running a model on your Mac, or with your ChatGPT plan through Codex. For the best speed, a Claude key with Haiku is the quickest and one of the cheapest."),
 ("Will it take over my mouse?", "While it works, yes. Move the mouse, press a key, scroll, press Escape or say \"stop\", and it stops at once."),
 ("Is it safe?", "It asks before it presses things like Send, Delete, Buy or Publish, before quitting an app and before running commands, and it never types into password fields. These rules run on the Mac. They match English words on labelled controls, so watch it work."),
 ("Which Macs does it run on?", "Apple silicon Macs with macOS 26 or later. Intel Macs are not supported."),
 ("Is it an OpenAI Skydive alternative?", "It does a similar job: you ask in plain words and it uses your Mac for you. Unlike Skydive it is open source, works with many AI providers including local models, and does not need a ChatGPT Pro plan."),
]
def faq_schema(items):
    return {"@context": "https://schema.org", "@type": "FAQPage", "mainEntity": [
        {"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in items]}
def faq_html(items):
    return ''.join(f'<details><summary>{html.escape(q)}</summary><p>{html.escape(a)}</p></details>' for q, a in items)
def crumbs(*pairs):
    return {"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": i + 1, "name": n, "item": u} for i, (n, u) in enumerate(pairs)]}

COMPARE = '''<table>
<tr><th></th><th>Slipstream</th><th>OpenAI Skydive</th><th>DeskDive</th><th>Freefall</th></tr>
<tr><td>Open source</td><td>Yes, MIT</td><td>No</td><td>Yes, MIT or Apache-2.0</td><td>Yes, MIT</td></tr>
<tr><td>AI models</td><td>Claude, OpenAI, Gemini, Groq, OpenRouter, DeepSeek, Ollama, LM Studio, any compatible server, or your ChatGPT plan</td><td>OpenAI only</td><td>Any: DeepSeek, Gemini, Ollama, Anthropic, any OpenAI-compatible server</td><td>OpenAI, Anthropic, Gemini, OpenRouter, local</td></tr>
<tr><td>Your voice</td><td>Turned into text on the Mac, never sent</td><td>—</td><td>Realtime voice APIs, or Whisper you run yourself</td><td>Sent to a speech service unless a local speech model is picked</td></tr>
<tr><td>Everyday commands with no AI call</td><td>Yes</td><td>—</td><td>Yes</td><td>Yes</td></tr>
<tr><td>Works with coding agents (MCP)</td><td>Not yet</td><td>—</td><td>Yes</td><td>—</td></tr>
<tr><td>Platforms</td><td>macOS 26, Apple silicon</td><td>macOS</td><td>macOS, Windows, Linux</td><td>macOS; Windows and Linux in preview</td></tr>
<tr><td>Price</td><td>Free, you pay your model usage</td><td>ChatGPT Pro</td><td>Free, you pay your model usage</td><td>Free, you pay your model usage</td></tr>
</table>
<p class="cap">As each project describes itself, December 2026. "—" means we could not check it. Respect to everyone building in this space: <a href="https://github.com/lymvista/DeskDive">DeskDive</a> and <a href="https://github.com/walidboulanouar/freefall">Freefall</a> are open source projects made with a lot of care. If one fits you better, use it.</p>'''

def cta(root):
    return f'''<div class="cta-box"><h2>Try Slipstream free</h2><p>One line in Terminal installs it. It checks the download against the release checksum first.</p>
<pre><code>{INSTALL}</code></pre><p><a class="btn" href="{REPO}">Get it on GitHub</a></p></div>'''

