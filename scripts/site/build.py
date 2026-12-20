#!/usr/bin/env python3
"""Slipstream site, third design: voice streams in, actions stream out."""
import os, sys, json, html, shutil
sys.path.insert(0, os.path.dirname(__file__))
from site_data import BASE, REPO, INSTALL, APP, FAQ, COMPARE, faq_schema, crumbs
from site_posts import POSTS

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'site')
DATE = '2026-12-20'
FONT = '<link rel="preconnect" href="https://api.fontshare.com" crossorigin><link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin><link href="https://api.fontshare.com/v2/css?f[]=satoshi@400,500,700&display=swap" rel="stylesheet"><link href="https://fonts.googleapis.com/css2?family=Geist+Mono:wght@400;500&display=swap" rel="stylesheet">'

CSS = r"""
:root{
  --night:#061418; --deep:#0A1F24; --panel:#0E2A2F; --fog:#EEF2F1; --paper:#F8FAF9; --ink:#0D1A1E; --slate:#5A6B6F; --mist:#B8CBC8; --mint:#3FE0B0; --mint-2:#6CF0C8; --teal:#0E6B57;
  --sans:"Satoshi",system-ui,-apple-system,sans-serif; --mono:"Geist Mono",ui-monospace,SFMono-Regular,Menlo,monospace;
  --max:1240px; --edge:clamp(20px,4vw,48px);
  --s-head:clamp(2.4rem,1.3rem + 3.6vw,4.6rem);
  --ease:cubic-bezier(.2,.8,.2,1);
}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%;scroll-behavior:smooth}
body{margin:0;background:var(--paper);color:var(--ink);font:400 17px/1.6 var(--sans);-webkit-font-smoothing:antialiased;-moz-osx-font-smoothing:grayscale;text-rendering:optimizeLegibility}
a{color:var(--teal);text-underline-offset:3px;transition:color .2s var(--ease)}a:hover{color:var(--ink)}
:focus-visible{outline:2px solid var(--mint);outline-offset:3px;border-radius:8px}
code,pre,.trace{font-family:var(--mono)}
.sr{position:absolute!important;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}
.frame{width:100%;max-width:calc(var(--max) + 2 * var(--edge));margin:0 auto;padding:0 var(--edge)}
h1,h2,h3{font-family:var(--sans);font-weight:700;margin:0;color:inherit}
h2{font-size:var(--s-head);letter-spacing:-.04em;line-height:1}
h3{font-size:1.3rem;letter-spacing:-.02em;line-height:1.2}
p{margin:0 0 1em;max-width:62ch}
.lead{font-size:clamp(1.1rem,1rem + .45vw,1.35rem);line-height:1.5;max-width:44ch;margin-top:22px}
.btn{display:inline-flex;align-items:center;justify-content:center;gap:10px;min-height:52px;padding:0 26px;border-radius:999px;font:600 1.02rem/1 var(--sans);text-decoration:none;border:0;cursor:pointer;transition:background .2s var(--ease),box-shadow .2s var(--ease),transform .2s var(--ease),color .2s var(--ease)}
.btn:hover{transform:translateY(-1px)}.btn:active{transform:translateY(0) scale(.98)}
.btn.go{background:var(--mint);color:var(--night)}.btn.go:hover{background:var(--mint-2);color:var(--night)}
.btn.ghost{color:#EAF2F1;box-shadow:inset 0 0 0 1.5px rgba(234,242,241,.35)}.btn.ghost:hover{color:#fff;box-shadow:inset 0 0 0 1.5px #EAF2F1}
.btn.dark{background:var(--ink);color:#fff}.btn.dark:hover{background:#000;color:#fff}
.btn .drop{width:12px;height:12px;border-radius:50%;background:var(--mint)}

/* bar */
.bar{position:absolute;top:0;left:0;right:0;z-index:20}
.barin{display:flex;align-items:center;gap:24px;height:72px}
.mark{display:flex;align-items:center;gap:10px;font-weight:700;font-size:1.1rem;letter-spacing:-.02em;color:#fff;text-decoration:none}
.mark img{width:26px;height:26px}
.bar nav{margin-left:auto;display:flex;gap:28px;align-items:center}
.bar nav a{color:#C9D8D6;text-decoration:none;font-weight:500}.bar nav a:hover{color:#fff}
.bar nav a.navdl{background:#EAF2F1;color:var(--night);padding:10px 18px;border-radius:999px;font-weight:600}.bar nav a.navdl:hover{background:#fff}
.page .bar{position:static;background:var(--night)}

/* hero */
.hero{position:relative;overflow:hidden;isolation:isolate;color:#EAF2F1;padding-top:72px;
  background:radial-gradient(110% 70% at 50% 66%,#0F3A3A 0%,#082126 46%,var(--night) 82%)}
.hero::after{content:"";position:absolute;inset:0;z-index:-1;pointer-events:none;background:radial-gradient(36% 26% at 50% 66%,rgba(63,224,176,.16),transparent 70%)}
.hero .copy{text-align:center;padding-top:clamp(40px,7vh,88px)}
.hero h1{font-weight:700;letter-spacing:-.045em;line-height:.95;font-size:clamp(2.9rem,1rem + 5.4vw,7.2rem);color:#fff}
.hero h1 span{display:block;white-space:nowrap}
.hero .lead{margin:24px auto 0;color:var(--mist);text-align:center}
.stage{position:relative;height:340px;margin-top:0}
.stage svg{position:absolute;left:50%;top:-40px;width:1440px;height:420px;margin-left:-720px}
.stage text{font-family:var(--sans);font-weight:500;text-rendering:geometricPrecision}
.stage .words{fill:#EAF2F1}
.stage .acts{fill:var(--mint);font-family:var(--mono);letter-spacing:-.01em}
.h-pill{position:absolute;left:50%;top:170px;transform:translate(-50%,-50%);display:flex;align-items:center;gap:16px;height:60px;transition:width .45s cubic-bezier(.2,.8,.2,1);padding:0 28px 0 24px;background:#020708;border-radius:999px;white-space:nowrap;
  box-shadow:0 0 0 1px rgba(63,224,176,.22),0 20px 60px rgba(0,0,0,.55),0 0 90px rgba(63,224,176,.16)}
.h-pill span{font-weight:500;font-size:18px;letter-spacing:-.01em;color:#fff;transition:color .3s var(--ease);flex:1;min-width:0}
.h-measure{position:absolute;visibility:hidden;white-space:nowrap;font:500 18px var(--sans);letter-spacing:-.01em}
.h-pill span.reply{color:var(--mint)}
.h-pill span.typing::after{content:"";display:inline-block;width:2px;height:1.05em;margin-left:2px;vertical-align:-3px;background:var(--mint);animation:caret 1s steps(1) infinite}
@keyframes caret{50%{opacity:0}}
.h-pill.quiet .bars i{animation-play-state:paused}
.h-orb{position:absolute;right:calc(100% + 16px);top:50%;width:52px;height:52px;margin-top:-26px;filter:drop-shadow(0 8px 22px rgba(63,224,176,.45))}
.bars{display:flex;gap:4px;align-items:center;height:26px}
.bars i{width:4px;height:26px;border-radius:2px;background:var(--mint);transform:scaleY(.25);animation:wv 1.1s cubic-bezier(.45,0,.55,1) infinite;will-change:transform}
.bars i:nth-child(2){animation-duration:.9s;animation-delay:-.3s}.bars i:nth-child(3){animation-duration:1.3s;animation-delay:-.6s}.bars i:nth-child(4){animation-duration:.8s;animation-delay:-.2s}.bars i:nth-child(5){animation-duration:1.2s;animation-delay:-.9s}.bars i:nth-child(6){animation-duration:1s;animation-delay:-.45s}
@keyframes wv{0%,100%{transform:scaleY(.22)}50%{transform:scaleY(1)}}
.hero .ctas{display:flex;gap:12px;justify-content:center;flex-wrap:wrap;padding-top:8px}
.hero .note{text-align:center;color:#8FA6A3;font-size:14px;margin:16px auto 0;padding-bottom:clamp(40px,7vh,80px);max-width:none}

/* chapters */
.chapter{padding:clamp(96px,12vw,168px) 0}
.dark{background:var(--deep);color:#EAF2F1}.dark .lead,.dark p{color:var(--mist)}.dark h2,.dark h3{color:#fff}.dark a{color:var(--mint)}
.fog{background:var(--fog)}
.mintfield{background:var(--mint);color:var(--night)}
.split{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,7fr);gap:clamp(32px,6vw,96px);align-items:center}
.split.top{align-items:start}
.split > *,.run > *,.qa > *,.lane > *,.facts > *{min-width:0}

/* try: a Mac screen */
.screen{position:relative;border-radius:24px;overflow:hidden;background:#1F3D48;min-height:520px;color:#fff;isolation:isolate;box-shadow:0 0 0 1px rgba(255,255,255,.06),0 30px 80px rgba(0,0,0,.4)}
.screen svg.wall{position:absolute;inset:0;width:100%;height:100%;z-index:-1}
.menubar{display:flex;align-items:center;gap:18px;height:30px;padding:0 16px;background:rgba(234,242,241,.12);font-size:13px;font-weight:500}
.menubar .clock{margin-left:auto}
.talk{position:absolute;left:50%;top:48px;transform:translateX(-50%);display:flex;flex-direction:column;align-items:center;gap:12px;width:min(560px,90%)}
.orb{width:42px;height:42px;filter:drop-shadow(0 6px 14px rgba(0,0,0,.35))}
.pill{width:100%;background:#020708;border-radius:999px;padding:8px 8px 8px 20px;display:flex;align-items:center;gap:14px;box-shadow:0 14px 40px rgba(0,0,0,.4)}
.waves{display:flex;gap:4px;align-items:center;height:22px;flex:none}
.waves i{width:4px;height:22px;border-radius:2px;background:var(--mint);transform:scaleY(.27)}
.listening .waves i{animation:wv 1s cubic-bezier(.45,0,.55,1) infinite}
.waves i:nth-child(2){animation-delay:-.3s}.waves i:nth-child(3){animation-delay:-.6s}.waves i:nth-child(4){animation-delay:-.15s}.waves i:nth-child(5){animation-delay:-.45s}
.pill input{flex:1;min-width:0;background:transparent;border:0;color:#fff;font:500 16px/1.3 var(--sans);outline:none;padding:10px 0}
.pill input::placeholder{color:#8FA6A3}
.pill button{flex:none;background:var(--mint);color:var(--night);border:0;border-radius:999px;font:600 14px var(--sans);height:38px;padding:0 18px;cursor:pointer;transition:background .2s var(--ease)}
.pill button:hover{background:var(--mint-2)}
.steps{width:100%;background:rgba(2,7,8,.82);border-radius:18px;padding:16px 20px;font-size:13.5px;line-height:1.75;min-height:132px}
.steps .trace div{opacity:0;transform:translateY(4px);transition:opacity .3s var(--ease),transform .3s var(--ease)}
.steps .trace div.on{opacity:1;transform:none}
.steps .route{font-family:var(--sans);font-weight:600;color:var(--mint);font-size:14px;margin-bottom:6px}
.steps .done{color:#fff;font-family:var(--sans);font-weight:600}
.window{position:absolute;right:5%;bottom:6%;width:min(58%,400px);background:var(--paper);color:var(--ink);border-radius:14px;box-shadow:0 24px 60px rgba(0,0,0,.4);overflow:hidden;transition:opacity .35s var(--ease),transform .35s var(--ease)}
.window.hidden{opacity:0;transform:translateY(12px)}
.window .tb{height:30px;background:#E3E9E8;display:flex;align-items:center;gap:7px;padding:0 12px}
.window .tb i{width:11px;height:11px;border-radius:50%;background:#C3CDCB}
.window .tb b{margin-left:10px;font-size:12px;font-weight:600;color:var(--slate)}
.window .body{padding:12px 18px;font-size:14px}
.window .row1{display:flex;justify-content:space-between;gap:16px;padding:9px 0}
.window .row1 + .row1{border-top:1px solid #E6ECEB}
.window .row1 b{font-weight:600}.window .row1 span{color:var(--teal);font-weight:600}

/* film */
.filmstage{position:relative;margin-top:clamp(44px,5vw,72px);padding:clamp(18px,3.5vw,56px);border-radius:32px;isolation:isolate;
  background:radial-gradient(70% 90% at 50% 100%,rgba(63,224,176,.28),rgba(63,224,176,0) 70%),#0B262B}
.film{border-radius:16px;overflow:hidden;background:#020708;box-shadow:0 0 0 1px rgba(255,255,255,.08),0 40px 90px rgba(0,0,0,.55)}
.chrome{display:flex;align-items:center;gap:8px;height:38px;padding:0 16px;background:#141C1F}
.chrome i{width:12px;height:12px;border-radius:50%;background:#FF5F57}.chrome i:nth-child(2){background:#FEBC2E}.chrome i:nth-child(3){background:#28C840}
.chrome span{flex:1;text-align:center;margin-right:52px;font-size:13px;font-weight:500;color:#8FA6A3}
.film video{display:block;width:100%;height:auto;aspect-ratio:16/9;background:#020708}

/* speeds */
.lane{display:grid;grid-template-columns:minmax(0,4fr) minmax(0,7fr);gap:32px;padding:30px 0;align-items:start}
.lane + .lane{border-top:1px solid rgba(13,26,30,.12)}
.lane .say{font-size:clamp(1.5rem,1.1rem + 1.4vw,2.4rem);font-weight:700;letter-spacing:-.03em;line-height:1.1}
.lane .t{font-weight:700;color:var(--teal);margin-bottom:6px}
.lane p{margin:0}
.track{height:8px;border-radius:4px;background:rgba(13,26,30,.08);margin-top:16px;overflow:hidden}
.track i{display:block;height:100%;background:var(--ink);border-radius:4px}

/* runs */
.runs{display:grid;gap:clamp(64px,9vw,120px);margin-top:clamp(48px,6vw,80px)}
.run{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,7fr);gap:clamp(28px,5vw,72px);align-items:center}
.run:nth-child(even){grid-template-columns:minmax(0,7fr) minmax(0,5fr)}.run:nth-child(even) .say-block{order:2}
.run video{width:100%;aspect-ratio:16/9;object-fit:cover;border-radius:18px;display:block;background:#020708;box-shadow:0 24px 60px rgba(13,26,30,.14)}
.run .q{font-size:clamp(1.5rem,1.1rem + 1.4vw,2.4rem);font-weight:700;letter-spacing:-.03em;line-height:1.12;margin:0 0 20px}
.run .trace{background:#061418;color:#CFE0DD;border-radius:14px;padding:16px 18px;font-size:13.5px;line-height:1.8}
.run .trace .done{color:var(--mint);font-family:var(--sans);font-weight:600}

/* providers */
.names{font-size:clamp(2.1rem,1.1rem + 3.4vw,4.6rem);font-weight:700;letter-spacing:-.04em;line-height:1.05;max-width:21ch;margin:0}
.names span{color:rgba(6,20,24,.3);transition:color .5s var(--ease)}.names span.lit{color:var(--night)}

/* trust */
.facts{display:grid;grid-template-columns:1fr 1fr;gap:clamp(32px,6vw,96px);margin-top:56px}
.facts ul{padding-left:1.1em;margin:18px 0 0}.facts li{margin:0 0 .8em;color:var(--mist)}


/* run windows */
.win{border-radius:14px;overflow:hidden;background:#020708;box-shadow:0 0 0 1px rgba(13,26,30,.1),0 30px 70px rgba(13,26,30,.18)}
.win video{border-radius:0!important;box-shadow:none!important;aspect-ratio:auto!important;height:auto}
.win .chrome{height:32px}.win .chrome i{width:11px;height:11px}

/* trust */
.truths{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:0;margin:56px 0 40px;border-top:1px solid rgba(234,242,241,.12)}
.truths > div{padding:34px 32px 34px 0;border-bottom:1px solid rgba(234,242,241,.12)}
.truths > div:not(:nth-child(3n+1)){padding-left:32px;border-left:1px solid rgba(234,242,241,.12)}
.truths h3{font-size:clamp(1.35rem,1.05rem + .9vw,1.9rem);letter-spacing:-.03em;line-height:1.15;margin-bottom:12px}
.truths p{margin:0;font-size:16px}

/* install */
.installgrid{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,7fr);gap:clamp(32px,6vw,96px);align-items:center;margin:clamp(44px,5vw,72px) 0 28px}
.steps3{list-style:none;margin:0;padding:0;counter-reset:s}
.steps3 li{counter-increment:s;position:relative;padding:0 0 30px 64px}
.steps3 li::before{content:counter(s);position:absolute;left:0;top:-2px;width:40px;height:40px;border-radius:50%;background:var(--ink);color:var(--mint);font-weight:700;display:flex;align-items:center;justify-content:center}
.steps3 li:not(:last-child)::after{content:"";position:absolute;left:19px;top:46px;bottom:6px;width:2px;background:rgba(13,26,30,.12)}
.steps3 h3{font-size:1.25rem;margin:6px 0 6px}
.steps3 p{margin:0;color:var(--slate);font-size:16px}
.term{border-radius:16px;overflow:hidden;background:#05100F;box-shadow:0 0 0 1px rgba(13,26,30,.12),0 40px 90px rgba(13,26,30,.25)}
.termbar{display:flex;align-items:center;gap:8px;height:42px;padding:0 10px 0 16px;background:#18211F}
.termbar i{width:12px;height:12px;border-radius:50%;background:#FF5F57}.termbar i:nth-child(2){background:#FEBC2E}.termbar i:nth-child(3){background:#28C840}
.termbar span{flex:1;text-align:center;font-size:13px;font-weight:500;color:#8FA6A3}
.termbar button{border:0;border-radius:8px;background:var(--mint);color:var(--night);font:600 13px var(--sans);height:28px;padding:0 14px;cursor:pointer;transition:background .2s var(--ease)}
.termbar button:hover{background:var(--mint-2)}
.term pre{margin:0;padding:22px 24px 26px;color:#EAF2F1;font-size:14px;line-height:1.9;white-space:pre-wrap;word-break:break-all}
.term .ps{color:var(--mint)}.term .out{color:#8FA6A3}.term .ok{color:#fff}
.term .cur{display:inline-block;width:9px;height:17px;background:var(--mint);vertical-align:-3px;animation:caret 1s steps(1) infinite}


/* mini pills */
.mini{display:inline-flex;align-items:center;gap:12px;background:#020708;color:#fff;border-radius:999px;padding:12px 20px 12px 16px;font-size:clamp(1rem,.9rem + .4vw,1.2rem);font-weight:500;letter-spacing:-.01em;line-height:1;box-shadow:0 12px 30px rgba(13,26,30,.18)}
.mb{display:flex;gap:3px;align-items:center;height:16px}
.mb i{width:3px;height:16px;border-radius:2px;background:var(--mint);transform:scaleY(.35);animation:wv 1.2s cubic-bezier(.45,0,.55,1) infinite}
.mb i:nth-child(2){animation-delay:-.4s}.mb i:nth-child(3){animation-delay:-.8s}.mb i:nth-child(4){animation-delay:-.2s}
.lane{align-items:center}

/* article band */
.band{position:relative;overflow:hidden;color:#EAF2F1;padding:clamp(48px,7vw,96px) 0 clamp(48px,6vw,80px);
  background:radial-gradient(80% 120% at 85% 120%,rgba(63,224,176,.22),transparent 60%),var(--night)}
.band .crumbs,.band .crumbs a{color:#8FA6A3}
.band h1{font-size:clamp(2.4rem,1.3rem + 3.6vw,4.4rem);letter-spacing:-.045em;line-height:1.02;margin:18px 0 14px;max-width:20ch;color:#fff}
.band .meta{color:#8FA6A3;margin:0}
.band + .frame article{padding-top:clamp(40px,5vw,64px)}

/* docs layout */
article.doc{max-width:none;display:grid;grid-template-columns:minmax(0,740px) minmax(0,1fr);column-gap:clamp(48px,7vw,128px);align-content:start}
article.doc > *{grid-column:1;min-width:0}
article.doc > .tablewrap,article.doc > video,article.doc > img,article.doc > .endcta,article.doc > .cap,article.doc > .win{grid-column:1 / -1}
article.doc > .win{margin:36px 0}
article.doc .win video{width:100%;height:auto;margin:0;border-radius:0;display:block}
article.doc > .side{grid-column:2;grid-row:1 / span 8;align-self:start;display:flex;flex-direction:column;gap:28px;padding-top:6px}
article.doc .tablewrap table{min-width:760px}
.toc{display:flex;flex-direction:column;gap:2px;border-left:2px solid rgba(13,26,30,.1);padding-left:18px}
.toc .toch{font-size:13px;font-weight:600;letter-spacing:0;color:var(--slate);margin:0 0 8px}
.toc a{color:var(--ink);text-decoration:none;font-weight:500;font-size:15px;padding:6px 0;transition:color .2s var(--ease)}
.toc a:hover{color:var(--teal)}
.sidecard{background:var(--deep);color:#EAF2F1;border-radius:20px;padding:26px;display:flex;flex-direction:column;align-items:flex-start;gap:12px}
.sidecard h2{color:#fff;font-size:1.4rem;margin:4px 0 0}
.sidecard p{color:var(--mist);font-size:15px;margin:0 0 6px}
.sidecard .btn{width:100%;min-height:48px}
.sidecard .sidelink{color:var(--mint);font-size:14px;font-weight:500;align-self:center}
article.doc h2[id]{scroll-margin-top:24px}
/* compare */
.tablewrap{overflow-x:auto;margin-top:48px;border-radius:20px;background:var(--paper);box-shadow:0 0 0 1px rgba(13,26,30,.08)}
table{width:100%;border-collapse:collapse;font-size:15.5px;min-width:780px}
th,td{padding:18px 20px;text-align:left;vertical-align:top}
tr + tr td{border-top:1px solid rgba(13,26,30,.08)}
th{font-weight:700;font-size:1.02rem;border-bottom:1px solid rgba(13,26,30,.12)}
th:nth-child(2),td:nth-child(2){background:rgba(63,224,176,.14)}
td:first-child{font-weight:600}
.cap{font-size:.9rem;color:var(--slate);margin-top:16px;max-width:80ch}

/* faq */
.qa{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,7fr);gap:clamp(20px,5vw,72px);padding:30px 0}
.qa + .qa{border-top:1px solid rgba(13,26,30,.12)}
.qa h3{font-size:clamp(1.25rem,1rem + .8vw,1.75rem);letter-spacing:-.025em}
.qa p{margin:0}

/* install */
.cmd{display:flex;gap:10px;align-items:stretch;margin:28px 0 20px}
.cmd pre{flex:1;min-width:0;margin:0;background:#020708;color:#EAF2F1;padding:18px 20px;border-radius:16px;overflow-x:auto;font-size:14px;box-shadow:0 0 0 1px rgba(63,224,176,.2)}
.cmd button{flex:none;border-radius:16px;border:0;background:var(--mint);color:var(--night);font:600 15px var(--sans);padding:0 22px;cursor:pointer;transition:background .2s var(--ease)}
.cmd button:hover{background:var(--mint-2)}

/* footer */
footer{background:var(--night);color:#9FB3B0;overflow:hidden;padding-top:clamp(88px,10vw,150px);position:relative;isolation:isolate}
footer::before{content:"";position:absolute;inset:0;z-index:-1;background:radial-gradient(60% 50% at 50% 100%,rgba(63,224,176,.14),transparent 70%)}
footer a{color:#DCE8E6;text-decoration:none}footer a:hover{color:var(--mint)}
footer .close{display:grid;grid-template-columns:minmax(0,7fr) minmax(0,5fr);gap:clamp(32px,5vw,80px);align-items:end;padding-bottom:clamp(64px,8vw,110px);border-bottom:1px solid rgba(234,242,241,.1)}
footer .close h2 span{display:block}
footer .close h2{color:#fff;font-size:clamp(2.4rem,1.2rem + 4vw,5rem);letter-spacing:-.045em;line-height:1}
footer .closego{display:flex;flex-wrap:wrap;gap:12px;align-items:center}
footer .closego p{flex-basis:100%;margin:6px 0 0;font-size:14px;color:#8FA6A3}
footer .cols{display:grid;grid-template-columns:minmax(0,5fr) repeat(3,minmax(0,2.4fr));gap:32px;padding:clamp(48px,6vw,80px) 0 40px}
footer .cols h3{color:#fff;font-size:15px;font-weight:600;letter-spacing:0;margin:0 0 14px}
footer .cols nav{display:flex;flex-direction:column;gap:10px;font-size:15px}
footer .about .mark{color:#fff;margin-bottom:14px}
footer .about p{font-size:15px;color:#9FB3B0;max-width:34ch}
footer .legal{display:flex;justify-content:space-between;gap:16px;flex-wrap:wrap;font-size:13.5px;color:#6F8784;padding-bottom:8px}
footer .giant{font-weight:700;letter-spacing:-.055em;font-size:20vw;line-height:1.12;color:var(--mint);white-space:nowrap;margin:clamp(32px,4vw,56px) 0 0;padding-bottom:clamp(20px,3vw,44px);text-align:left;display:block;width:max-content}

/* articles */
.page main{background:var(--paper)}
article{max-width:760px;padding:clamp(48px,7vw,96px) 0 clamp(72px,9vw,128px)}
article h1{font-size:clamp(2.4rem,1.3rem + 3.6vw,4.2rem);letter-spacing:-.045em;line-height:1;margin:16px 0 14px}
article h2{font-size:clamp(1.6rem,1.2rem + 1.4vw,2.3rem);letter-spacing:-.035em;margin:52px 0 14px}
article .meta{color:var(--slate);margin-bottom:32px}
article img,article video{width:100%;border-radius:16px;display:block;margin:28px 0}
article ul{padding-left:1.2em}article li{margin-bottom:.55em}
article .tablewrap table{min-width:640px}
article .tablewrap{margin-left:0;margin-right:0}
.crumbs{font-size:.9rem;color:var(--slate)}.crumbs a{color:var(--slate)}
.endcta{background:var(--deep);color:#EAF2F1;border-radius:24px;padding:clamp(28px,4vw,48px);margin-top:64px}
.endcta h2{color:#fff;font-size:clamp(1.8rem,1.3rem + 1.8vw,2.8rem);margin:0 0 12px}
.endcta p{color:var(--mist)}
.endcta pre{background:#020708;color:#EAF2F1;padding:16px 18px;border-radius:12px;overflow-x:auto;font-size:13.5px}
.posts{margin-top:36px}
.posts a{display:block;text-decoration:none;color:var(--ink);padding:30px 0}
.posts a + a{border-top:1px solid rgba(13,26,30,.12)}
.posts a h3{font-size:clamp(1.4rem,1.1rem + 1vw,2rem);letter-spacing:-.03em;margin-bottom:8px;transition:color .2s var(--ease)}
.posts a:hover h3{color:var(--teal)}
.posts a p{color:var(--slate);margin:0}

@media (max-width:1100px){
  .stage svg{transform:scale(.8);transform-origin:720px 210px}
}
@media (max-width:900px){
  .split,.run,.run:nth-child(even),.facts,.qa,.lane,footer .close,.installgrid{grid-template-columns:1fr}
  .run:nth-child(even) .say-block{order:0}
  .truths{grid-template-columns:1fr}.truths > div{padding:26px 0!important;border-left:0!important}
  footer .cols{grid-template-columns:1fr 1fr}footer .about{grid-column:1/-1}
  .bar nav a.hide{display:none}
  article.doc{grid-template-columns:1fr}
  article.doc > .side{grid-column:1;grid-row:auto;order:99}
  article.doc > .side .toc{display:none}
  .chapter{padding:clamp(64px,12vw,110px) 0}
  .runs{gap:64px}
  .lane{gap:14px;padding:24px 0}
  .stage svg{transform:scale(.66)}
  .filmstage{padding:12px;border-radius:22px}
  .tablewrap table{min-width:680px;font-size:14px}
  .tablewrap th:first-child,.tablewrap td:first-child{position:sticky;left:0;z-index:1;background:var(--paper);box-shadow:1px 0 0 rgba(13,26,30,.08)}
}
@media (max-width:640px){
  .hero .copy{padding-top:40px}
  .hero h1{font-size:clamp(2.5rem,11.5vw,3.4rem)}
  .hero h1 span{white-space:normal}
  .stage{height:230px}
  .stage svg{transform:scale(.5);top:-95px}
  .h-pill{top:115px;left:20px;right:20px;transform:translateY(-50%);width:auto!important;justify-content:flex-start;height:auto;min-height:52px;padding:12px 20px;gap:12px;border-radius:26px;white-space:normal;max-width:none}
  .h-pill span{flex:0 1 auto}
  .h-pill span{font-size:15px;line-height:1.3}
  .h-orb{display:none}
  .hero .ctas .btn{width:100%}
  .filmstage{padding:6px;border-radius:16px}.film{border-radius:12px}
  .chrome{height:30px;padding:0 10px;gap:6px}.chrome i{width:9px;height:9px}
  .chrome span{margin-right:30px;font-size:12px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
  .names{font-size:clamp(1.9rem,9vw,2.6rem)}
  .truths h3{font-size:1.35rem}
  .steps3 li{padding-left:56px}
  .term pre{font-size:12.5px;padding:16px}
  .cmd{flex-direction:column}.cmd button{height:48px}
}
@media (prefers-reduced-motion:reduce){*{animation:none!important;transition:none!important}html{scroll-behavior:auto}}
"""

def page(path, title, desc, body, schema=None, kind='website'):
    url = f'{BASE}/{path}/' if path else f'{BASE}/'
    root = '../' * (path.count('/') + 1) if path else './'
    s = ''.join(f'<script type="application/ld+json">{json.dumps(x, ensure_ascii=False)}</script>' for x in (schema or []))
    doc = f'''<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{html.escape(title)}</title>
<meta name="description" content="{html.escape(desc)}">
<link rel="canonical" href="{url}">
<meta property="og:type" content="{kind}"><meta property="og:site_name" content="Slipstream">
<meta property="og:title" content="{html.escape(title)}"><meta property="og:description" content="{html.escape(desc)}">
<meta property="og:url" content="{url}"><meta property="og:image" content="{BASE}/assets/og.jpg">
<meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="{html.escape(title)}">
<meta name="twitter:description" content="{html.escape(desc)}"><meta name="twitter:image" content="{BASE}/assets/og.jpg">
<meta name="theme-color" content="#061418">
<link rel="icon" href="{root}assets/logo.svg" type="image/svg+xml">
{FONT}
<link rel="stylesheet" href="{root}assets/site.css">
{s}
</head><body class="{'home' if not path else 'page'}">
<header class="bar"><div class="frame barin">
<a class="mark" href="{root}"><img src="{root}assets/logo.svg" alt="" width="26" height="26">Slipstream</a>
<nav><a class="hide" href="{root}#runs">Real runs</a><a class="hide" href="{root}openai-skydive-alternative/">Skydive alternative</a><a href="{root}blog/">Blog</a><a class="hide" href="{REPO}">GitHub</a><a class="navdl" href="{REPO}/releases">Download</a></nav>
</div></header>
<main>
{body}
</main>
<footer>
<div class="frame">
<div class="close">
<h2><span>Say it once.</span> <span>Your Mac does it.</span></h2>
<div class="closego"><a class="btn go" href="{REPO}/releases">Download for Mac</a><a class="btn ghost" href="{REPO}">Star it on GitHub</a>
<p>Free and open source. macOS 26 on Apple silicon.</p></div>
</div>
<div class="cols">
<div class="about"><a class="mark" href="{root}"><img src="{root}assets/logo.svg" alt="" width="26" height="26">Slipstream</a><p>Talk to your Mac. It clicks, types and opens things for you, with the AI you choose. Your voice never leaves your Mac.</p></div>
<nav aria-label="Product"><h3>Product</h3><a href="{root}#try">Watch it work</a><a href="{root}#runs">Real runs</a><a href="{root}#install">Install</a><a href="{REPO}/releases">Releases</a></nav>
<nav aria-label="Learn"><h3>Learn</h3><a href="{root}voice-control-mac/">Voice control for Mac</a><a href="{root}openai-skydive-alternative/">OpenAI Skydive alternative</a><a href="{root}blog/">Blog</a></nav>
<nav aria-label="Project"><h3>Project</h3><a href="{REPO}">GitHub</a><a href="{REPO}/blob/main/CONTRIBUTING.md">Contribute</a><a href="{REPO}/blob/main/SECURITY.md">Security</a><a href="{REPO}/blob/main/LICENSE">MIT license</a></nav>
</div>
<div class="legal"><span>Not affiliated with OpenAI, Anthropic, Google or Apple.</span><span>Made in the open, 2026.</span></div>
<div class="giant" aria-hidden="true">Slipstream</div>
</div></footer>
<script>
// The wordmark fills the content width exactly, at any window size.
(() => {{ const g = document.querySelector('footer .giant'); if (!g) return;
  const fit = () => {{ const f = g.parentElement, cs = getComputedStyle(f), w = f.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
    g.style.fontSize = '100px'; g.style.fontSize = (100 * w / g.getBoundingClientRect().width).toFixed(2) + 'px'; }};
  document.fonts.ready.then(fit); addEventListener('resize', fit); }})();
</script>
</body></html>'''
    d = os.path.join(OUT, path)
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, 'index.html'), 'w').write(doc)
    return url

def endcta(root):
    return f'''<div class="endcta"><h2>Install Slipstream</h2><p>Free and open source. One line in Terminal installs it, after checking the download against the release checksum.</p>
<pre><code>{INSTALL}</code></pre><p style="margin:18px 0 0"><a class="btn go" href="{REPO}"><span class="drop"></span>Get it on GitHub</a></p></div>'''

# Real traces, as Slipstream printed them on December 19, 2026.
RUNS = [
 ("find flights from Los Angeles to Tokyo next Friday", "fast", ["Open www.google.com"], "Flights Los Angeles to Tokyo, results loading",
  [("Los Angeles → Tokyo", "Fri, Dec 25"), ("Round trip", "Tue, Dec 29"), ("Cheapest", "$1,616")], "Google Flights"),
 ("show only nonstop flights", "fast", ["Press element 29", "Press element 11", "Checking"], "Showing nonstop flights only",
  [("United · ANA, nonstop", "$2,253"), ("ANA · United, nonstop", "$2,253"), ("Singapore Airlines, nonstop", "$2,501")], "Google Flights"),
 ("next tab", "instant", ["Press ctrl+Tab"], "Done", None, None),
 ("open excalidraw and draw a simple diagram of how a website works", "fast", ["Open excalidraw.com", "Paste", "Press shift+1", "Checking"], "Done: Browser, Server and Database, with four labelled arrows.",
  [("Browser", "Sends request"), ("Server", "Queries data"), ("Database", "Returns data")], "Excalidraw"),
]
ROUTE = {"instant": "Runs at once on your Mac, no AI call", "fast": "Fast lane: text only, about 0.4 s to start"}

WALL = '''<svg class="wall" viewBox="0 0 1200 640" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
<rect width="1200" height="640" fill="#2E4B5C"/>
<g fill="none" stroke="#3FE0B0" stroke-linecap="round">
<path d="M-40 520 C 240 470, 420 560, 700 500 S 1100 420, 1260 470" stroke-opacity=".55" stroke-width="2"/>
<path d="M-40 552 C 260 500, 440 590, 720 530 S 1110 450, 1260 500" stroke-opacity=".35" stroke-width="2"/>
<path d="M-40 584 C 280 530, 460 620, 740 560 S 1120 480, 1260 530" stroke-opacity=".22" stroke-width="2"/>
<path d="M-40 616 C 300 560, 480 650, 760 590 S 1130 510, 1260 560" stroke-opacity=".12" stroke-width="2"/>
</g></svg>'''

home = f'''
<section class="hero" aria-labelledby="h">
<div class="frame copy">
<h1 id="h"><span>Talk to your Mac.</span> <span>It does the work.</span></h1>
<p class="lead">Say what you want. Slipstream clicks, types and opens things for you, with the AI you choose. Your voice never leaves your Mac.</p>
</div>
<div class="stage" aria-hidden="true">
<svg id="streams" viewBox="0 0 1440 420">
<defs>
<path id="in1" d="M-60 40 C 200 30, 330 210, 470 210"/>
<path id="in2" d="M-60 210 L 470 210"/>
<path id="in3" d="M-60 385 C 200 395, 330 210, 470 210"/>
<path id="out1" d="M906 210 C 1080 210, 1220 40, 1500 30"/>
<path id="out2" d="M906 210 L 1500 210"/>
<path id="out3" d="M906 210 C 1080 210, 1220 380, 1500 392"/>
<linearGradient id="fade" x1="0" x2="1"><stop offset="0" stop-color="#fff" stop-opacity="0"/><stop offset=".18" stop-color="#fff"/><stop offset=".82" stop-color="#fff"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>
<mask id="m" maskUnits="userSpaceOnUse" x="0" y="0" width="1440" height="420"><rect width="1440" height="420" fill="url(#fade)"/></mask>
<linearGradient id="inF" gradientUnits="userSpaceOnUse" x1="270" x2="450" y1="0" y2="0"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#000"/></linearGradient>
<linearGradient id="outF" gradientUnits="userSpaceOnUse" x1="920" x2="1080" y1="0" y2="0"><stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#fff"/></linearGradient>
<mask id="mi" maskUnits="userSpaceOnUse" x="-100" y="0" width="1640" height="420"><rect x="-100" width="1640" height="420" fill="url(#inF)"/></mask>
<mask id="mo" maskUnits="userSpaceOnUse" x="-100" y="0" width="1640" height="420"><rect x="-100" width="1640" height="420" fill="url(#outF)"/></mask>
</defs>
<g mask="url(#m)">
<g fill="none" stroke="#3FE0B0" stroke-opacity=".16" stroke-width="1.25"><use href="#in1"/><use href="#in2"/><use href="#in3"/><use href="#out1"/><use href="#out2"/><use href="#out3"/></g>
<g mask="url(#mi)"><text class="words" font-size="21" opacity=".5" dy="-8"><textPath href="#in1" data-speed="24">play skribbl · draw how a website works · tell me when the download finishes · </textPath></text>
<text class="words" font-size="25" opacity=".95" dy="-10"><textPath href="#in2" data-speed="34">find flights to Tokyo next Friday · only nonstop · scroll down · close Brave · </textPath></text>
<text class="words" font-size="19" opacity=".42" dy="-8"><textPath href="#in3" data-speed="20">open YouTube and play some lo-fi · next tab · make a folder called Trip · </textPath></text></g>
<g mask="url(#mo)"><text class="acts" font-size="16" opacity=".5" dy="-8"><textPath href="#out1" data-speed="22">Open excalidraw.com · Paste · Press shift+1 · Checking · Done · </textPath></text>
<text class="acts" font-size="19" opacity=".95" dy="-10"><textPath href="#out2" data-speed="32">Open www.google.com · Press element 29 · Press element 11 · Checking · Showing nonstop flights only · </textPath></text>
<text class="acts" font-size="15" opacity=".42" dy="-8"><textPath href="#out3" data-speed="18">Press ctrl+Tab · Scroll down · Quit Brave · Done · </textPath></text></g>
</g>
</svg>
<div class="h-pill" id="hpill"><img class="h-orb" src="assets/logo.svg" alt="" width="52" height="52"><div class="bars"><i></i><i></i><i></i><i></i><i></i><i></i></div><span id="hsay">find flights to Tokyo next Friday</span></div>
</div>
<div class="frame">
<div class="ctas"><a class="btn go" href="{REPO}/releases">Download for Mac</a><a class="btn ghost" href="{REPO}">Read the code on GitHub</a></div>
<p class="note">Free and open source · macOS 26 on Apple silicon</p>
</div>
</section>
<script>
(() => {{
  // Streams end exactly at the drop and start exactly at the pill, whatever the font measures.
  const svg = document.getElementById('streams'), pill = document.getElementById('hpill');
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  function fit() {{
    const r = svg.getBoundingClientRect(), p = pill.getBoundingClientRect(), k = 1440 / r.width;
    const orb = pill.querySelector('.h-orb'), o = getComputedStyle(orb).display !== 'none' ? orb.getBoundingClientRect() : p;
    const L = (o.left - r.left) * k - 6, R = (p.right - r.left) * k + 6, Y = ((p.top + p.bottom) / 2 - r.top) * k;
    const set = (id, d) => document.getElementById(id).setAttribute('d', d);
    set('in1', `M-60 40 C 200 30, ${{L - 140}} ${{Y}}, ${{L}} ${{Y}}`); set('in2', `M-60 ${{Y}} L ${{L}} ${{Y}}`); set('in3', `M-60 385 C 200 395, ${{L - 140}} ${{Y}}, ${{L}} ${{Y}}`);
    set('out1', `M${{R}} ${{Y}} C ${{R + 170}} ${{Y}}, 1220 40, 1500 30`); set('out2', `M${{R}} ${{Y}} L 1500 ${{Y}}`); set('out3', `M${{R}} ${{Y}} C ${{R + 170}} ${{Y}}, 1220 380, 1500 392`);
    const g = (id, a, b) => {{ const e = document.getElementById(id); e.setAttribute('x1', a); e.setAttribute('x2', b); }};
    g('inF', L - 190, L - 20); g('outF', R + 20, R + 170);
  }}
  function flow() {{
    svg.querySelectorAll('textPath').forEach(tp => {{
      const unit = tp.dataset.unit || (tp.dataset.unit = tp.textContent);
      tp.textContent = unit; const len = tp.parentNode.getComputedTextLength();
      tp.textContent = unit.repeat(Math.ceil(2400 / len) + 1);
      tp.setAttribute('startOffset', -len);
      if (still) return;
      const an = document.createElementNS('http://www.w3.org/2000/svg', 'animate');
      an.setAttribute('attributeName', 'startOffset'); an.setAttribute('from', -len); an.setAttribute('to', 0);
      an.setAttribute('dur', (len / +tp.dataset.speed).toFixed(2) + 's'); an.setAttribute('repeatCount', 'indefinite');
      tp.appendChild(an); an.beginElement();
    }});
  }}
  // The pill says one real request after another, then Slipstream's own reply.
  const SAY = [
    ['find flights to Tokyo next Friday', 'Flights Los Angeles to Tokyo, results loading'],
    ['only nonstop', 'Showing nonstop flights only'],
    ['draw how a website works', 'Done: Browser, Server and Database'],
    ['next tab', 'Done, with no AI call'],
    ['write a packing list for a beach weekend', 'Packing list is written'],
    ['play skribbl', 'SlipStream guessed the word!'],
  ];
  const say = document.getElementById('hsay');
  const ruler = document.createElement('span'); ruler.className = 'h-measure'; ruler.setAttribute('aria-hidden', 'true'); document.body.appendChild(ruler);
  // Size the pill to its words, ease to that size, and keep the streams attached to it every frame while it moves.
  function sizeTo(text) {{
    ruler.textContent = text;
    const cs = getComputedStyle(pill), bars = pill.querySelector('.bars').getBoundingClientRect().width;
    const w = Math.ceil(ruler.getBoundingClientRect().width + bars + parseFloat(cs.columnGap || 16) + parseFloat(cs.paddingLeft) + parseFloat(cs.paddingRight) + 6);
    pill.style.width = innerWidth <= 640 ? '' : Math.min(w, innerWidth - 32) + 'px';
    const end = performance.now() + 520;
    (function follow(t) {{ fit(); if (t < end) requestAnimationFrame(follow); }})(performance.now());
  }}
  let n = 0;
  function speak() {{
    const [q, a] = SAY[n++ % SAY.length]; let i = 0;
    say.classList.remove('reply'); pill.classList.remove('quiet'); say.textContent = '';
    sizeTo(q);
    setTimeout(() => {{
      say.classList.add('typing');
      const t = setInterval(() => {{
        say.textContent = q.slice(0, ++i);
        if (i >= q.length) {{ clearInterval(t); setTimeout(() => {{
          say.classList.remove('typing'); say.classList.add('reply'); pill.classList.add('quiet'); say.textContent = a; sizeTo(a);
          setTimeout(speak, 2000); }}, 650); }}
      }}, 45);
    }}, 380);
  }}
  document.fonts.ready.then(() => {{ sizeTo(say.textContent); fit(); flow(); if (!still) setTimeout(speak, 1800); }});
  addEventListener('resize', fit);
}})();
</script>

<section class="chapter dark" id="try" aria-labelledby="tryh"><div class="frame">
<div class="split top"><h2 id="tryh">Watch it work.</h2>
<p class="lead" style="margin-top:0">Real runs on a Mac, one sentence each: it plays Skribbl, finds flights to Tokyo, filters to nonstop and draws a diagram. Nothing is staged.</p></div>
<div class="filmstage"><div class="film"><div class="chrome" aria-hidden="true"><i></i><i></i><i></i><span>Real runs, recorded on a Mac</span></div><video controls autoplay muted loop playsinline preload="metadata" poster="assets/launch.jpg" width="1280" height="720" aria-label="Slipstream launch video: real runs of Skribbl, Google Flights and Excalidraw"><source src="assets/launch.mp4" type="video/mp4"></video></div></div>
<p class="cap">Music: “Voxel Revolution” by Kevin MacLeod (incompetech.com), licensed under <a href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</a>. Press play with sound on to hear it.</p>
</div></section>

<section class="chapter fog" aria-labelledby="speed"><div class="frame split top">
<div><h2 id="speed">Most of what you ask needs no AI at all.</h2></div>
<div class="scale">
<div class="lane"><div class="say"><span class="mini"><span class="mb"><i></i><i></i><i></i><i></i></span>next tab</span></div><div><div class="t">Instant, on your Mac</div><p>Everyday requests like scroll, close, next tab, zoom or go to a site run straight away with no AI call.</p><div class="track"><i style="width:3%"></i></div></div></div>
<div class="lane"><div class="say"><span class="mini"><span class="mb"><i></i><i></i><i></i><i></i></span>find flights to Tokyo</span></div><div><div class="t">Fast lane, about 0.4 s</div><p>A small text-only call reads the names of buttons and fields instead of a picture, and starts during your last words.</p><div class="track"><i style="width:22%"></i></div></div></div>
<div class="lane"><div class="say"><span class="mini"><span class="mb"><i></i><i></i><i></i><i></i></span>play skribbl</span></div><div><div class="t">Full agent, with a screenshot</div><p>Only when the words on screen are not enough, like a game, a canvas or a video, does it add a picture of the screen.</p><div class="track"><i style="width:68%"></i></div></div></div>
</div>
</div></section>

<section class="chapter" id="runs" aria-labelledby="real"><div class="frame">
<h2 id="real">Real runs, one sentence each.</h2>
<div class="runs">
<div class="run"><div class="say-block"><div class="q">“Find flights to Tokyo next Friday.” Then “Only nonstop.”</div>
<div class="trace">Open www.google.com<br>Press element 29<br>Press element 11<br>Checking<br><span class="done">Showing nonstop flights only</span></div></div>
<div class="win"><div class="chrome" aria-hidden="true"><i></i><i></i><i></i><span>Google Flights</span></div><video autoplay muted loop playsinline preload="none" poster="assets/flights.jpg" width="1280" height="752" aria-label="Slipstream opening Google Flights from Los Angeles to Tokyo and filtering to nonstop flights"><source src="assets/flights.mp4" type="video/mp4"></video></div></div>
<div class="run"><div class="say-block"><div class="q">“Draw how a website works.” Then “Give each box a different color.”</div>
<div class="trace">Open excalidraw.com<br>Paste<br>Press shift+1<br>Checking<br><span class="done">Done: Browser, Server and Database, with four labelled arrows.</span></div></div>
<div class="win"><div class="chrome" aria-hidden="true"><i></i><i></i><i></i><span>Excalidraw</span></div><video autoplay muted loop playsinline preload="none" poster="assets/diagram.jpg" width="1280" height="752" aria-label="Slipstream drawing a browser, server and database diagram in Excalidraw"><source src="assets/diagram.mp4" type="video/mp4"></video></div></div>
<div class="run"><div class="say-block"><div class="q">“Play Skribbl.” It takes its turn and the other players guess.</div>
<p>Games, canvases and video need eyes, so this is the full agent at work. It keeps looking and acting until you say stop, and hands control straight back if you touch the mouse.</p></div>
<div class="win"><div class="chrome" aria-hidden="true"><i></i><i></i><i></i><span>skribbl.io</span></div><video autoplay muted loop playsinline preload="none" poster="assets/skribbl.jpg" width="1280" height="720" aria-label="Slipstream drawing its word in a live skribbl.io game, then guessing another player's word"><source src="assets/skribbl.mp4" type="video/mp4"></video></div></div>
</div>
</div></section>

<section class="chapter mintfield" aria-labelledby="ai"><div class="frame">
<h2 id="ai" class="sr">Works with the AI you choose</h2>
<p class="names" id="names">Use <span>Claude</span>, <span>OpenAI</span>, <span>Gemini</span>, <span>Groq</span>, <span>OpenRouter</span>, <span>DeepSeek</span>, <span>Ollama</span>, <span>LM Studio</span>, any compatible server, or <span>your ChatGPT plan</span>.</p>
<p style="margin-top:28px;font-size:var(--s-lead);max-width:46ch">Your key, your choice, kept in your Keychain. With Ollama or LM Studio on your Mac, nothing leaves your computer at all.</p>
</div></section>

<section class="chapter dark" aria-labelledby="trust"><div class="frame">
<h2 id="trust">Private by default. Careful by design.</h2>
<div class="truths">
<div><h3>Your voice never leaves your Mac.</h3><p>Apple's on-device speech turns it into text while you talk.</p></div>
<div><h3>No account. No analytics.</h3><p>No server of ours. History is off unless you turn it on, and then it stays on the Mac.</p></div>
<div><h3>Your key stays in your Keychain.</h3><p>It only ever goes to the provider it belongs to.</p></div>
<div><h3>Risky steps wait for you.</h3><p>Send, Delete, Buy, Publish, quitting apps and running commands always ask first.</p></div>
<div><h3>Never types a password.</h3><p>Password fields are blacked out of every picture and never typed into.</p></div>
<div><h3>Touch the mouse and it stops.</h3><p>Move the mouse, press a key or say “stop”, and control comes straight back to you.</p></div>
</div>
<p class="cap" style="color:#8FA6A3;max-width:90ch">What does go to the AI provider you pick, with your own key: what you said as text, the window in front with its controls and text, the titles of other windows and, for harder requests, a screenshot. You can turn page text off and list private apps and sites. The safety rules match English words on labelled controls, so watch it work.</p>
</div></section>

<section class="chapter" aria-labelledby="cmp"><div class="frame">
<h2 id="cmp">How it compares.</h2>
<div class="tablewrap">{COMPARE.split('<p class="cap">')[0]}</div>
<p class="cap">As each project describes itself, December 2026. “—” means we could not check it. Respect to everyone building in this space: <a href="https://github.com/lymvista/DeskDive">DeskDive</a> and <a href="https://github.com/walidboulanouar/freefall">Freefall</a> are open source projects made with a lot of care. If one fits you better, use it.</p>
</div></section>

<section class="chapter fog" aria-labelledby="faq"><div class="frame">
<h2 id="faq">Questions people ask.</h2>
<div style="margin-top:36px">{''.join(f'<div class="qa"><h3>{html.escape(q)}</h3><p>{html.escape(a)}</p></div>' for q, a in FAQ)}</div>
</div></section>

<section class="chapter" id="install" aria-labelledby="ins"><div class="frame">
<div class="split top"><h2 id="ins">Install it.</h2>
<p class="lead" style="margin-top:0">One line in Terminal. It checks the download against the release checksum, then puts Slipstream in Applications. Needs an Apple silicon Mac with macOS 26 or later.</p></div>
<div class="installgrid">
<ol class="steps3">
<li><h3>Paste the line in Terminal</h3><p>Open Terminal, paste it, press Return.</p></li>
<li><h3>Click Open Anyway, once</h3><p>Slipstream is not signed with a paid Apple Developer ID, so macOS asks the first time. Open System Settings › Privacy &amp; Security and click Open Anyway.</p></li>
<li><h3>Allow what it asks for</h3><p>Microphone and Speech Recognition to hear you, Accessibility to click and type, Screen Recording to look when words are not enough.</p></li>
</ol>
<div class="term">
<div class="termbar"><i></i><i></i><i></i><span>Terminal</span><button type="button" id="copy">Copy</button></div>
<pre><code><span class="ps">~ %</span> <span id="cmdtext">{INSTALL}</span>
<span class="out">Looking up the newest release...</span>
<span class="out">Downloading Slipstream-0.1.0.zip...</span>
<span class="out ok">Installed. Opening Slipstream...</span>
<span class="ps">~ %</span> <span class="cur"></span></code></pre>
</div>
</div>
<p class="cap">Prefer a download? Get the zip from <a href="{REPO}/releases">GitHub Releases</a> and drag Slipstream to Applications. Or build it yourself from the source.</p>
</div></section>

<script>
(() => {{
  const RUNS = {json.dumps(RUNS)};
  const ROUTE = {json.dumps(ROUTE)};
  const $ = id => document.getElementById(id);
  const pill = $('pill'), ask = $('ask'), route = $('route'), trace = $('trace'), win = $('win');
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  let timer = [], userTyped = false;
  const later = (f, ms) => timer.push(setTimeout(f, still ? 0 : ms));
  const clear = () => {{ timer.forEach(clearTimeout); timer = []; }};
  function show(steps, done, lane, w) {{
    route.textContent = ROUTE[lane] || lane;
    trace.innerHTML = '';
    win.classList.add('hidden');
    steps.concat([done]).forEach((s, i) => {{
      const d = document.createElement('div'); d.textContent = s;
      if (i === steps.length) d.className = 'done';
      trace.appendChild(d);
      later(() => d.classList.add('on'), 450 + i * 520);
    }});
    if (w) later(() => {{
      $('wint').textContent = w[1];
      $('winb').innerHTML = w[0].map(([a, b]) => `<div class="row1"><b>${{a}}</b><span>${{b}}</span></div>`).join('');
      win.classList.remove('hidden');
    }}, 450 + steps.length * 520);
  }}
  function typeOut(text, then) {{
    pill.classList.add('listening'); ask.value = '';
    if (still) {{ ask.value = text; pill.classList.remove('listening'); return then(); }}
    [...text].forEach((c, i) => later(() => {{ ask.value += c; }}, 40 * i));
    later(() => {{ pill.classList.remove('listening'); then(); }}, 40 * text.length + 250);
  }}
  let k = 0;
  function loop() {{
    if (userTyped) return;
    const [q, lane, steps, done, rows, title] = RUNS[k++ % RUNS.length];
    typeOut(q, () => {{ show(steps, done, lane, rows ? [rows, title] : null); later(loop, 4200); }});
  }}
  // The same everyday grammar the app runs without a model (a short subset of Instant.swift).
  const INSTANT = [
    [/^scroll (up|down)( a (little|lot|bit))?$/, m => `Scroll ${{m[1]}}`], [/^page (up|down)$/, m => `Scroll ${{m[1]}} a page`],
    [/^(go to |switch to )?(the )?(next|previous|last) tab$/, m => m[3] === 'next' ? 'Press ctrl+Tab' : 'Press ctrl+shift+Tab'],
    [/^close (this |the )?tab$/, () => 'Press cmd+w'], [/^zoom (in|out)$/, m => m[1] === 'in' ? 'Press cmd+=' : 'Press cmd+-'],
    [/^undo( that| it| this)?$/, () => 'Press cmd+z'], [/^copy$/, () => 'Press cmd+c'], [/^paste$/, () => 'Press cmd+v'],
    [/^select (all|everything)$/, () => 'Press cmd+a'], [/^(reload|refresh)( (the|this) (page|tab)| page| tab)?$/, () => 'Press cmd+r'],
    [/^(go )?back$/, () => 'Press cmd+['], [/^go forward$/, () => 'Press cmd+]'], [/^find( on (this|the) page)?$/, () => 'Press cmd+f'],
    [/^(open |create )?(a )?new tab$/, () => 'Press cmd+t'], [/^mute( the)?( sound| volume)?$/, () => 'Set volume to 0'],
    [/^(set |turn )?(the )?(volume|sound) (to )?(\\d{{1,3}})( ?%| percent)?$/, m => `Set volume to ${{m[5]}}`],
    [/^(close|quit) ([a-z0-9 ]{{2,30}})$/, m => /\\b(this|that|it|all|window|windows|tabs?|everything)\\b/.test(m[2]) ? null : `Quit ${{m[2]}}`],
    [/^open ([a-z0-9.]{{2,20}}( [a-z0-9.]{{2,20}}){{0,2}})$/, m => /\\b(and|then|to|in|on|the|my|a|new|file|folder|with)\\b/.test(m[1]) ? null : `Open ${{m[1]}}`],
  ];
  function classify(raw) {{
    const s = raw.toLowerCase().replace(/\\s+/g, ' ').replace(/^please |,? please$/g, '').replace(/[.!?, ]+$/, '').trim();
    for (const [re, f] of INSTANT) {{ const m = s.match(re); if (m) {{ const a = f(m); if (a) return ['instant', [a]]; }} }}
    if (/\\b(draw|play|game|video|canvas|watch|keep score|whenever|paint|sketch)\\b/.test(s))
      return ['Full agent: a game, canvas or video needs a picture of the screen', ['Looks at the screen', 'Acts, then looks again']];
    return ['fast', ['Reads the controls and text on screen', 'Plans the clicks and typing', 'Checks it worked']];
  }}
  if (pill) {{
  ask.addEventListener('focus', () => {{ userTyped = true; clear(); pill.classList.remove('listening'); }});
  ask.addEventListener('input', () => pill.classList.toggle('listening', ask.value.length > 0));
  pill.addEventListener('submit', e => {{
    e.preventDefault(); clear(); pill.classList.remove('listening');
    const t = ask.value.trim(); if (!t) return;
    const [lane, steps] = classify(t);
    show(steps, lane === 'instant' ? 'Done, with no AI call' : 'This is how it would run it', lane, null);
  }});
  const io = new IntersectionObserver(es => es.forEach(e => {{ if (e.isIntersecting && !userTyped && !timer.length) loop(); }}));
  io.observe($('screen'));
  }}
  // Provider names light up one at a time.
  const names = [...document.querySelectorAll('#names span')]; let n = 0;
  if (!still && names.length) setInterval(() => {{ names.forEach(x => x.classList.remove('lit')); names[n++ % names.length].classList.add('lit'); }}, 1400);
  else names.forEach(x => x.classList.add('lit'));
  $('copy').addEventListener('click', async () => {{ try {{ await navigator.clipboard.writeText($('cmdtext').textContent); $('copy').textContent = 'Copied'; }} catch {{ $('copy').textContent = 'Select it'; }} setTimeout(() => $('copy').textContent = 'Copy', 1800); }});
}})();
</script>
'''

shutil.rmtree(os.path.join(OUT, 'blog'), ignore_errors=True)
for d in ('openai-skydive-alternative', 'voice-control-mac'): shutil.rmtree(os.path.join(OUT, d), ignore_errors=True)
urls = [page('', 'Slipstream: talk to your Mac, it does the work (free, open source)',
             'Slipstream is a free, open-source Mac app you control with your voice. It clicks, types, opens apps and finds files using Claude, OpenAI, Gemini or a local model. Your voice never leaves your Mac.',
             home, [APP, faq_schema(FAQ)])]

import re as _re
def _slug(t):
    return _re.sub(r'[^a-z0-9]+', '-', _re.sub(r'<[^>]+>', '', t).lower()).strip('-')

def doc(body, root, cta=True, side_title='On this page'):
    """Article layout: reading column on the left, a side rail on the right, wide blocks across both."""
    heads = []
    def add_id(m):
        text = m.group(1); sid = _slug(text); heads.append((sid, _re.sub(r'<[^>]+>', '', text)))
        return f'<h2 id="{sid}">{text}</h2>'
    body = _re.sub(r'<h2>(.*?)</h2>', add_id, body)
    toc = ''.join(f'<a href="#{i}">{html.escape(t)}</a>' for i, t in heads)
    side = (f'<aside class="side"><nav class="toc" aria-label="{side_title}"><h2 class="toch">{side_title}</h2>{toc}</nav>' if toc else '<aside class="side">') + \
        f'<div class="sidecard"><img src="{root}assets/logo.svg" alt="" width="36" height="36"><h2>Try Slipstream</h2><p>Talk to your Mac. Free and open source, and your voice never leaves your Mac.</p><a class="btn go" href="{REPO}/releases">Download for Mac</a><a class="sidelink" href="{REPO}">Read the code on GitHub</a></div></aside>'
    return f'<div class="frame"><article class="doc">{side}{body}{endcta(root) if cta else ""}</article></div>'

def band(crumbs, h1, meta):
    return f'<section class="band"><div class="frame"><div class="crumbs">{crumbs}</div><h1>{html.escape(h1)}</h1><p class="meta">{meta}</p></div></section>'

def art(path, crumb, h1, meta, body, root):
    return band(f'<a href="{root}">Home</a> › {crumb}', h1, meta) + doc(body, root)

def table(root):
    return '<div class="tablewrap">' + COMPARE.split('<p class="cap">')[0] + '</div><p class="cap">As each project describes itself, December 2026. “—” means we could not check it. Respect to everyone building in this space: <a href="https://github.com/lymvista/DeskDive">DeskDive</a> and <a href="https://github.com/walidboulanouar/freefall">Freefall</a> are open source projects made with a lot of care. If one fits you better, use it.</p>'

vid = lambda root, n, alt, w=1280, h=752: f'<div class="win"><div class="chrome" aria-hidden="true"><i></i><i></i><i></i><span>{"Google Flights" if n == "flights" else "Excalidraw" if n == "diagram" else "skribbl.io"}</span></div><video autoplay muted loop playsinline preload="none" poster="{root}assets/{n}.jpg" width="{w}" height="{h}" aria-label="{alt}"><source src="{root}assets/{n}.mp4" type="video/mp4"></video></div>'

sky = f'''<p>OpenAI Skydive lets ChatGPT use your computer for you. It is closed source, works with OpenAI models only, and needs a ChatGPT Pro plan. If you want the same idea without those limits, Slipstream is a free, open-source Mac app that does it with the AI you choose.</p>
<h2>What is the same</h2>
<p>You ask in plain words and it uses your Mac: opens apps and sites, clicks, types, fills things in, and checks the result. “Find flights to Tokyo next Friday” opens the search with the right cities and date. “Draw how a website works” draws a diagram in Excalidraw.</p>
{vid('../', 'flights', 'Slipstream opening Google Flights and filtering to nonstop flights')}
<h2>What is different</h2>
<ul><li><b>Open source, MIT license.</b> Read the code, change it, build it yourself.</li>
<li><b>Any AI.</b> Claude, OpenAI, Gemini, Groq, OpenRouter, DeepSeek, or a model on your own Mac with Ollama or LM Studio. Your ChatGPT plan works too, through Codex.</li>
<li><b>Voice first, and private.</b> Hold a key and talk. Speech is turned into text on your Mac and never sent.</li>
<li><b>Instant everyday commands.</b> “Scroll down”, “next tab” or “close Brave” run with no AI call at all.</li>
<li><b>Free.</b> You pay only your model usage, or nothing with a local model.</li></ul>
<h2>Side by side</h2>{table('../')}
<h2>What Slipstream does not do yet</h2>
<p>It runs only on Apple silicon Macs with macOS 26. There is no Windows or Linux version, and it does not plug into coding agents through MCP yet. Its safety rules match English words on labelled controls, so watch it work.</p>'''
urls.append(page('openai-skydive-alternative', 'Free open-source OpenAI Skydive alternative for Mac | Slipstream',
    'Looking for an OpenAI Skydive alternative? Slipstream is a free, open-source Mac app that uses your computer for you with Claude, Gemini, OpenAI or a local model, and keeps your voice on your Mac.',
    art('', 'OpenAI Skydive alternative', 'A free, open-source alternative to OpenAI Skydive for Mac', 'Updated December 2026', sky, '../'),
    [APP, faq_schema([FAQ[7], FAQ[0], FAQ[1], FAQ[2]]), crumbs(('Home', BASE + '/'), ('OpenAI Skydive alternative', BASE + '/openai-skydive-alternative/'))], 'article'))

voice = f'''<p>macOS has Voice Control built in, and it is great for saying exact commands like “click Save”. Slipstream is for the other kind of request: say what you want done, in your own words, and an AI works out the clicks and typing.</p>
<h2>How it feels</h2>
<p>Hold right Alt (or the key you pick), talk, and let go. “Open YouTube and play some lo-fi.” “Make a folder called Trip on my desktop and open it in VS Code.” “Reply to Anna and say I'll be ten minutes late.” It starts acting while you are still finishing the sentence, and you can keep talking to add or correct something. Say “stop” or touch the mouse and it stops.</p>
{vid('../', 'diagram', 'Slipstream drawing a diagram in Excalidraw from one spoken request')}
<h2>Your voice stays on your Mac</h2>
<p>Slipstream uses Apple's on-device speech recognition. The sound is turned into text on the Mac and never leaves it. Only the text of your request goes to the AI provider you picked, with your own key.</p>
<h2>Fast by design</h2>
<p>Everyday commands like “scroll down”, “next tab”, “close Brave” or “go to github.com” run on the Mac with no AI call. Most other requests go to a small text-only fast lane in about 0.4 s. A screenshot is only added when the words on screen are not enough.</p>
<h2>Built-in Voice Control or Slipstream?</h2>
<div class="tablewrap"><table><tr><th></th><th>Slipstream</th><th>macOS Voice Control</th></tr>
<tr><td>Best for</td><td>Jobs in your own words</td><td>Exact spoken commands, full hands-free use</td></tr>
<tr><td>Understands goals (“find flights to Tokyo”)</td><td>Yes, with the AI you choose</td><td>No</td></tr>
<tr><td>Needs an AI model</td><td>Yes, cloud or local</td><td>No</td></tr>
<tr><td>Price</td><td>Free and open source; you pay model usage</td><td>Free, built in</td></tr></table></div>
<p style="margin-top:18px">They work well together: use Voice Control for precise commands and Slipstream for whole tasks.</p>'''
urls.append(page('voice-control-mac', 'AI voice control for Mac: say it, and your Mac does it | Slipstream',
    'Control your Mac with your voice in plain words. Slipstream is a free, open-source app that turns requests like "find flights to Tokyo" into clicks and typing, with speech kept on your Mac.',
    art('', 'Voice control for Mac', 'Control your Mac with your voice, using AI', 'Updated December 2026', voice, '../'),
    [APP, crumbs(('Home', BASE + '/'), ('Voice control for Mac', BASE + '/voice-control-mac/'))], 'article'))

cards = ''.join(f'<a href="{slug}/"><h3>{html.escape(t)}</h3><p>{html.escape(d)}</p></a>' for slug, t, d, _ in POSTS)
urls.append(page('blog', 'Slipstream blog: AI voice control and computer use on Mac',
    'Notes on voice control, AI computer use, privacy and speed on the Mac, from the people who make Slipstream.',
    band('<a href="../">Home</a> › Blog', 'Notes on talking to your Mac', 'Voice control, AI computer use, privacy and speed.') + doc(f'<div class="posts">{cards}</div>', '../', cta=False),
    [crumbs(('Home', BASE + '/'), ('Blog', BASE + '/blog/'))]))
for slug, t, d, body in POSTS:
    body = body.replace('<img src="../../assets/how-it-works.png"', '<img src="../../assets/how-it-works.png"').replace(COMPARE, table('../../'))
    a = {"@context": "https://schema.org", "@type": "BlogPosting", "headline": t, "description": d, "datePublished": DATE, "dateModified": DATE,
         "author": {"@type": "Organization", "name": "Slipstream contributors"}, "image": BASE + '/assets/og.jpg', "mainEntityOfPage": f'{BASE}/blog/{slug}/'}
    urls.append(page(f'blog/{slug}', f'{t} | Slipstream', d,
        band('<a href="../../">Home</a> › <a href="../">Blog</a>', t, 'December 20, 2026') + doc(body, '../../'),
        [a, crumbs(('Home', BASE + '/'), ('Blog', BASE + '/blog/'), (t, f'{BASE}/blog/{slug}/'))], 'article'))

open(os.path.join(OUT, 'assets', 'site.css'), 'w').write(CSS)
open(os.path.join(OUT, '404.html'), 'w').write(f'<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Not found | Slipstream</title><meta name="robots" content="noindex">{FONT}<link rel="stylesheet" href="{BASE}/assets/site.css"><main class="frame"><article><h1>That page is not here.</h1><p><a class="btn go" href="{BASE}/"><span class="drop"></span>Go to Slipstream</a></p></article></main></html>')
open(os.path.join(OUT, 'sitemap.xml'), 'w').write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + ''.join(f'<url><loc>{u}</loc><lastmod>{DATE}</lastmod></url>\n' for u in urls) + '</urlset>\n')
print('\n'.join(urls))
