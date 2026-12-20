from site_data import *
POSTS = [
 ('your-voice-stays-on-your-mac', 'Why Slipstream turns your voice into text on your Mac',
  'Slipstream never sends your voice anywhere. Here is how on-device speech works, what does leave your Mac, and how to keep private apps private.',
  '''<p>Most voice assistants send your recording to a server. Slipstream does not. When you hold the talk key, Apple's on-device speech recognition turns the sound into text on your Mac, while you talk. The sound itself never leaves your computer.</p>
<h2>What does leave your Mac</h2>
<p>To do the work, an AI needs to know what you asked and what is on screen. So the provider you picked, with your own key, receives: what you said as text, the app and window in front, the names of its controls and its text, the titles of other open windows and, for harder requests, a screenshot of that display.</p>
<p>Nothing else goes anywhere. There is no account, no analytics and no server of ours. Keys are kept in your Keychain. History is off unless you turn it on, and then it stays on the Mac.</p>
<h2>Keeping private things private</h2>
<p>In Settings you can turn page text off, and list private apps and sites whose contents are never read. A screenshot shows the whole display, so a private window beside the one you are using can still appear in it. Hide secrets before asking for help with that screen.</p>
<h2>Want nothing to leave at all?</h2>
<p>Run a model on your own Mac with Ollama or LM Studio. Then your request, the screen and the answer all stay on your computer.</p>'''),
 ('instant-commands-no-ai', 'Most Mac requests do not need an AI call',
  'Scroll down, next tab, close Brave, go to a site: Slipstream runs everyday commands instantly on the Mac and saves the AI for real work. Here is how the fast path works.',
  '''<p>"Scroll down" does not need a large language model. Neither does "next tab", "close Brave", "zoom in" or "go to github.com". Slipstream recognises everyday requests like these and runs them on the Mac straight away, with no AI call, no cost and no wait.</p>
<h2>Three lanes</h2>
<p><b>Instant.</b> Everyday commands run at once on the Mac.</p>
<p><b>Fast lane.</b> Most other requests go to a small text-only call that reads the names of buttons and fields instead of a picture. It takes about 0.4 s and starts during your last words.</p>
<p><b>Full agent.</b> Only when the words on screen are not enough does Slipstream add a screenshot, for things like games, canvases and video.</p>
<img src="../../assets/how-it-works.png" alt="How Slipstream routes a request through instant commands, the fast lane or the full agent" loading="lazy" width="1600" height="720">
<h2>Other tricks that save time</h2>
<ul><li>Each action runs as soon as the AI finishes writing it, before the rest of the reply arrives.</li>
<li>The newest screen frame is always in memory, and macOS says when the screen stops changing, so there are no fixed waits.</li>
<li>If nothing on screen changed after a step, Slipstream says so in one line instead of sending the same picture again.</li>
<li>Safety checks are local rules, not another model call.</li></ul>'''),
 ('use-any-ai-model-on-mac', 'Use Claude, ChatGPT, Gemini or a local model to control your Mac',
  'Slipstream works with Claude, OpenAI, Gemini, Groq, OpenRouter, DeepSeek, Ollama, LM Studio and your ChatGPT plan. How to pick one, and what each costs.',
  '''<p>Slipstream is a bridge: the AI does the thinking, and Slipstream gives it what is on screen and does what it says. That means you choose the AI.</p>
<h2>Supported providers</h2>
<ul><li>Claude (Anthropic)</li><li>OpenAI</li><li>Gemini</li><li>Groq</li><li>OpenRouter</li><li>DeepSeek</li><li>Ollama or LM Studio on your own Mac</li><li>Any compatible server</li><li>Your ChatGPT plan, through Codex</li></ul>
<h2>Which one should you pick?</h2>
<p><b>For speed:</b> a Claude key with Haiku is the quickest and one of the cheapest.</p>
<p><b>For no API key at all:</b> run a model locally with Ollama or LM Studio, or use your ChatGPT plan through Codex.</p>
<p><b>For privacy:</b> a local model keeps everything on your Mac.</p>
<p>Your key is stored in your login Keychain and only ever sent to the provider it belongs to. It is never written to a file or a log.</p>'''),
 ('ai-computer-use-mac-compared', 'AI that uses your Mac: Slipstream, OpenAI Skydive, DeskDive and Freefall',
  'A fair look at four ways to let AI use your computer: OpenAI Skydive, Slipstream, DeskDive and Freefall. Open source, models, voice privacy, platforms and price.',
  f'''<p>AI that can use your computer is moving fast, and there are now several good options. Here is an honest look at four of them, each described the way it describes itself.</p>
<h2>The short version</h2>
<ul><li><b>OpenAI Skydive</b>: the closed, polished option for ChatGPT Pro users. OpenAI models only.</li>
<li><b>Slipstream</b>: a Mac app you talk to. Speech stays on the Mac, works with almost any AI, free and MIT licensed.</li>
<li><b><a href="https://github.com/lymvista/DeskDive">DeskDive</a></b>: a small Rust tool for macOS, Windows and Linux that gives coding agents like Claude Code and Cursor control of the desktop through MCP.</li>
<li><b><a href="https://github.com/walidboulanouar/freefall">Freefall</a></b>: an open-source voice agent for macOS, with Windows and Linux in preview.</li></ul>
<h2>Side by side</h2>
{COMPARE}
<h2>Which one fits you</h2>
<p>If you already pay for ChatGPT Pro and only use OpenAI, Skydive is the simplest. If you live in a coding agent or need Windows or Linux, look at DeskDive. If you want to talk to your Mac in plain words, keep your voice private and choose your own AI, try Slipstream.</p>
<p>Respect to everyone building in this space. More open tools means more people get to use their computer this way.</p>'''),
]
