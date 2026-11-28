"""Build one PDF per lab question into submission/.

Each PDF combines: the question, the relevant source files, the matching
section of docs/REPORT.md, any screenshots in docs/screenshots/ whose names
start with the experiment prefix, and the full command transcript from
outputs/. Re-run after adding screenshots:

    python docs/build_pdfs.py
Requires: pip install markdown ; Google Chrome or Microsoft Edge.
"""
import base64, html, re, shutil, subprocess, sys
from pathlib import Path

import markdown

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "submission"
SHOTS = ROOT / "docs" / "screenshots"
REPORT = (ROOT / "docs" / "REPORT.md").read_text(encoding="utf-8")
REPO_URL = "https://github.com/diksha12345612/Devopslab2"
ROLL = "2301010320"
LAB = "Lab 2 — Containerization & Kubernetes Orchestration"

BROWSERS = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "google-chrome", "chromium", "msedge",
]

# Lines that are progress noise in the transcripts
NOISE = re.compile(
    r"Pulling fs layer|Pull complete|Waiting$|Verifying Checksum|Download complete|"
    r"Downloading|Extracting|^ *[0-9a-f]{12} (Waiting|Downloading|Extracting|Pull)|"
    r"Waiting for deployment .* rollout to finish|If you don't see a command prompt|"
    r"All commands and output from this session"
)

QUESTIONS = [
    dict(n=1, marks=5, title="Deploy an application to a Kubernetes (Minikube) cluster",
         task="Deploy an application to a Kubernetes (Minikube) cluster using Deployment and Service manifests, and verify the running pods.",
         files=["k8s/configmap.yaml", "k8s/deployment.yaml", "k8s/service.yaml", "scripts/exp1-k8s-deploy.sh"],
         sections=["## 4. Architecture", "## 9."], logs=["exp1-k8s-deploy"], shots="exp1"),
    dict(n=2, marks=5, title="Implement Kubernetes deployment strategies",
         task="Implement Kubernetes deployment strategies such as rolling updates and rollbacks, and demonstrate scaling of the application replicas.",
         files=["k8s/deployment.yaml", "scripts/exp2-k8s-strategies.sh"],
         sections=["## 10."], logs=["exp2-k8s-strategies"], shots="exp2"),
    dict(n=3, marks=10, title="Containerization and orchestration report",
         task="Prepare a containerization and orchestration report describing the architecture, deployment strategy, scaling results, and observations with screenshots.",
         files=[], sections=["__ALL__"], logs=[], shots=""),
    dict(n=4, marks=5, title="Containerize a sample application using Docker",
         task="Write a Dockerfile, build the image, and run the container. Document the image layers and container behavior.",
         files=["Dockerfile", ".dockerignore", "src/app.js", "src/routes/index.js", "src/routes/health.js", "scripts/exp4-containerize.sh"],
         sections=["## 3. Application", "## 5."], logs=["exp4-containerize"], shots="exp4"),
    dict(n=5, marks=5, title="Manage Docker containers and images",
         task="List, start, stop, remove containers, tag and push images to a registry, and use Docker Compose for multi-container setups.",
         files=["docker-compose.yml", "compose/nginx.conf", "scripts/exp5-manage.sh"],
         sections=["## 6."], logs=["exp5-manage"], shots="exp5"),
    dict(n=6, marks=5, title="Docker Storage",
         task="Demonstrate loss of container-layer data after container deletion, and permanent storage using a Docker named volume and a bind mount.",
         files=["scripts/exp6-storage.sh"], sections=["## 7."], logs=["exp6-storage"], shots="exp6"),
    dict(n=7, marks=5, title="Docker Network",
         task="Demonstrate communication between two containers through a Docker network, using container names and container IP addresses.",
         files=["scripts/exp7-network.sh"], sections=["## 8."], logs=["exp7-network"], shots="exp7"),
    dict(n=8, marks=5, title="Configure continuous deployment",
         task="Configure continuous deployment using Kubernetes by integrating the deployment with the CI/CD pipeline and automating manifest application.",
         files=[".github/workflows/ci-cd.yml", "scripts/exp8-cd-deploy.sh", "__tests__/app.test.js"],
         sections=["## 11."], logs=["exp8-cd-deploy"], shots="exp8"),
    dict(n=9, marks=5, title="Record of all tools, files, commands and observations",
         task="Record all Dockerfiles, Kubernetes manifests, commands, screenshots, and observations for each experiment.",
         files=["Dockerfile", ".dockerignore", "docker-compose.yml", "compose/nginx.conf",
                "k8s/configmap.yaml", "k8s/deployment.yaml", "k8s/service.yaml",
                ".github/workflows/ci-cd.yml", "package.json", "scripts/lib.sh"],
         sections=["## 2. Environment", "## Appendix A", "## 12."],
         logs=["exp4-containerize", "exp5-manage", "exp6-storage", "exp7-network",
               "exp1-k8s-deploy", "exp2-k8s-strategies", "exp8-cd-deploy"], shots="*"),
]

CSS = """
@page { size: A4; margin: 16mm 14mm 16mm 14mm; }
body { font-family: 'Segoe UI', Arial, sans-serif; font-size: 10.5pt; color: #1a1a1a; line-height: 1.45; }
.cover { border-bottom: 3px solid #1f4e79; padding-bottom: 10px; margin-bottom: 18px; }
.cover .lab { color: #1f4e79; font-size: 11pt; font-weight: 600; }
.cover h1 { font-size: 20pt; margin: 4px 0 8px; }
.meta { font-size: 9.5pt; color: #444; }
.meta td { padding: 1px 14px 1px 0; border: none; }
.task { background: #eef4fa; border-left: 4px solid #1f4e79; padding: 8px 12px; margin: 12px 0; }
h2 { color: #1f4e79; font-size: 14pt; border-bottom: 1px solid #c9d6e3; padding-bottom: 3px; margin-top: 22px; page-break-after: avoid; }
h3 { font-size: 11.5pt; margin-top: 16px; page-break-after: avoid; }
code { font-family: Consolas, 'Cascadia Mono', monospace; font-size: 9pt; background: #f3f3f3; padding: 0 3px; border-radius: 3px; }
pre { font-family: Consolas, 'Cascadia Mono', monospace; font-size: 8.3pt; background: #f6f8fa; border: 1px solid #dde3ea;
      border-radius: 5px; padding: 8px 10px; white-space: pre-wrap; word-break: break-all; line-height: 1.32; }
pre code { background: none; padding: 0; font-size: inherit; }
pre.term { background: #0f1720; color: #d7e0ea; border-color: #0f1720; }
pre.term .cmd { color: #7ee787; font-weight: 600; }
pre.term .sec { color: #79c0ff; font-weight: 600; }
pre.term .note { color: #e3b341; }
.file { font-family: Consolas, monospace; font-size: 9pt; font-weight: 600; color: #555; margin: 12px 0 2px; }
table { border-collapse: collapse; margin: 8px 0; font-size: 9.5pt; width: 100%; }
th, td { border: 1px solid #ccd5df; padding: 4px 7px; text-align: left; vertical-align: top; }
th { background: #eef2f6; }
blockquote { color: #555; border-left: 3px solid #ccc; margin-left: 0; padding-left: 10px; }
figure { margin: 10px 0 16px; page-break-inside: avoid; }
figure img { max-width: 100%; border: 1px solid #ccc; }
figcaption { font-size: 9pt; color: #555; margin-top: 3px; }
.pb { page-break-before: always; }
"""


def report_section(heading):
    """Text of REPORT.md from a heading up to the next heading of the same level."""
    if heading == "__ALL__":
        return REPORT
    level = len(heading.split(" ")[0])
    start = REPORT.index(heading)
    nxt = re.compile(r"^#{1,%d} " % level, re.M)
    m = nxt.search(REPORT, start + len(heading))
    return REPORT[start:m.start() if m else len(REPORT)]


def md(text):
    text = re.sub(r"^> Screenshot:.*$", "", text, flags=re.M)
    text = re.sub(r"^---\s*$", "", text, flags=re.M)
    return markdown.markdown(text, extensions=["tables", "fenced_code"])


def term_html(log_text):
    out = []
    for line in log_text.splitlines():
        if NOISE.search(line):
            continue
        esc = html.escape(line)
        if line.startswith("$ "):
            esc = f'<span class="cmd">{esc}</span>'
        elif line.startswith("===================="):
            esc = f'<span class="sec">{esc}</span>'
        elif line.startswith("# "):
            esc = f'<span class="note">{esc}</span>'
        out.append(esc)
    text = re.sub(r"\n{3,}", "\n\n", "\n".join(out))
    return f'<pre class="term">{text}</pre>'


def shots_for(prefix):
    if not prefix or not SHOTS.exists():
        return []
    imgs = sorted(p for p in SHOTS.iterdir() if p.suffix.lower() in (".png", ".jpg", ".jpeg"))
    return imgs if prefix == "*" else [p for p in imgs if p.name.startswith(prefix)]


def img_tag(p):
    mime = "image/png" if p.suffix.lower() == ".png" else "image/jpeg"
    data = base64.b64encode(p.read_bytes()).decode()
    cap = p.stem.replace("-", " ").replace("_", " ")
    return f'<figure><img src="data:{mime};base64,{data}"><figcaption>Screenshot: {html.escape(cap)}</figcaption></figure>'


def build_html(q):
    parts = [f"""<div class="cover"><div class="lab">{LAB}</div>
<h1>Q{q['n']}. {html.escape(q['title'])}</h1>
<table class="meta"><tr><td><b>Roll no:</b> {ROLL}</td><td><b>Marks:</b> {q['marks']}</td><td><b>Date:</b> 28 Nov 2026</td></tr>
<tr><td colspan="3"><b>Repository:</b> {REPO_URL}</td></tr></table></div>
<div class="task"><b>Task:</b> {html.escape(q['task'])}</div>"""]

    if q["n"] == 3:
        body = REPORT.split("\n", 3)[3]  # drop the report's own title block
        body = re.sub(r"^\*\*Repository:\*\*.*$", "", body, count=1, flags=re.M)
        parts.append(md(body))
    else:
        parts.append("<h2>Implementation, results and observations</h2>")
        for s in q["sections"]:
            parts.append(md(report_section(s)))

    imgs = shots_for(q["shots"] if q["n"] != 3 else "*")
    if imgs:
        parts.append('<h2 class="pb">Screenshots</h2>')
        parts += [img_tag(p) for p in imgs]

    if q["files"]:
        parts.append('<h2 class="pb">Source files</h2>')
        for f in q["files"]:
            body = (ROOT / f).read_text(encoding="utf-8")
            parts.append(f'<div class="file">{html.escape(f)}</div><pre><code>{html.escape(body)}</code></pre>')

    for i, name in enumerate(q["logs"]):
        cls = ' class="pb"' if i == 0 or q["n"] == 9 else ""
        parts.append(f"<h2{cls}>Command transcript — outputs/{name}.log</h2>")
        parts.append("<p>Every command run for this experiment and its full output, captured while the script ran.</p>")
        parts.append(term_html((ROOT / "outputs" / f"{name}.log").read_text(encoding="utf-8")))

    return f"""<!doctype html><html><head><meta charset="utf-8">
<title>Q{q['n']} - {html.escape(q['title'])}</title><style>{CSS}</style></head>
<body>{''.join(parts)}</body></html>"""


def browser():
    for b in BROWSERS:
        if Path(b).exists() or shutil.which(b):
            return b
    sys.exit("Chrome or Edge not found")


def main():
    OUT.mkdir(exist_ok=True)
    tmp = OUT / "_html"
    tmp.mkdir(exist_ok=True)
    exe = browser()
    for q in QUESTIONS:
        slug = re.sub(r"[^A-Za-z0-9]+", "-", q["title"]).strip("-")
        h = tmp / f"Q{q['n']}.html"
        h.write_text(build_html(q), encoding="utf-8")
        pdf = OUT / f"Q{q['n']}-{slug}.pdf"
        subprocess.run([exe, "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
                        f"--print-to-pdf={pdf}", h.as_uri()], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(f"{pdf.name:70s} {pdf.stat().st_size // 1024:>5} KB")
    shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
