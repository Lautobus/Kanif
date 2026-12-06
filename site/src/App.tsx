import { useState, type CSSProperties, type ReactNode } from "react";
import { AnimatePresence, motion } from "motion/react";
import { Button } from "@/components/ui/button";
import { InputCopy } from "@/components/ui/input-copy";
import { PanelDemo, MenuBarStrip } from "@/components/panel-demo";
import { ColorWindow } from "@/components/color-window";
import { ToolDock } from "@/components/tool-dock";
import { spring } from "@/lib/springs";
import { DOWNLOAD_URL, REPO_URL, VERSION, img, tool, type Tool } from "@/content";
import { cn } from "@/lib/utils";

const enter = (i: number) => ({ "--i": i }) as CSSProperties;

export default function App() {
  return (
    <>
      <a href="#main" className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-50 focus:rounded-md focus:bg-white focus:px-3 focus:py-2">
        Skip to content
      </a>
      <Nav />
      <main id="main">
        <Hero />
        <CaptureSection />
        <PickSection />
        <MediaSection />
        <SystemSection />
        <PrivacySection />
        <InstallSection />
      </main>
      <Footer />
    </>
  );
}

// MARK: Frame

function Container({ className, children }: { className?: string; children: ReactNode }) {
  return <div className={cn("mx-auto w-full max-w-[1160px] px-6 md:px-10", className)}>{children}</div>;
}

function Section({ id, ground, className, children }: {
  id?: string;
  ground?: boolean;
  className?: string;
  children: ReactNode;
}) {
  return (
    <section id={id} className={cn("border-t border-border py-20 md:pb-24 md:pt-28", ground && "bg-ground", className)}>
      <Container>{children}</Container>
    </section>
  );
}

function Heading({ title, lead }: { title: string; lead?: ReactNode }) {
  return (
    <>
      <h2 className="max-w-[16em] text-[32px] font-bold leading-[1.1] tracking-[-0.02em] md:text-[40px]">{title}</h2>
      {lead && <p className="mt-4 max-w-[34em] text-[18px] leading-[1.5] text-ink-2 md:text-[19px]">{lead}</p>}
    </>
  );
}

function Nav() {
  return (
    <header className="sticky top-0 z-30 border-b border-border bg-white">
      <Container className="flex h-16 items-center justify-between">
        <a href="#main" className="flex items-center gap-2.5 rounded-md">
          <img src={img("icons/kanif.png")} alt="" width={30} height={30} className="size-[30px]" />
          <span className="text-[17px] font-semibold tracking-[-0.01em]">Kanif</span>
        </a>
        <nav aria-label="Main" className="flex items-center gap-5 text-[15px] sm:gap-7">
          <a href="#tools" className="hidden text-muted-foreground transition-colors duration-150 hover:text-foreground sm:inline">Tools</a>
          <a href="#privacy" className="hidden text-muted-foreground transition-colors duration-150 hover:text-foreground sm:inline">Privacy</a>
          <a href="#install" className="text-muted-foreground transition-colors duration-150 hover:text-foreground">Install</a>
          <a href={REPO_URL} className="text-muted-foreground transition-colors duration-150 hover:text-foreground">GitHub</a>
        </nav>
      </Container>
    </header>
  );
}

function DownloadButtons() {
  return (
    <div className="flex flex-wrap items-center gap-3">
      <Button asChild variant="primary" className="h-11 rounded-[10px] px-5 text-[16px] leading-6">
        <a href={DOWNLOAD_URL}>Download Kanif {VERSION}</a>
      </Button>
      <Button asChild variant="secondary" className="h-11 rounded-[10px] px-5 text-[16px] leading-6">
        <a href={REPO_URL}>View the source</a>
      </Button>
    </div>
  );
}

// MARK: Hero

function Hero() {
  const [shown, setShown] = useState<Tool | null>(null);
  return (
    <Container className="grid grid-cols-1 items-center gap-12 py-14 md:py-20 lg:min-h-[calc(100svh-64px)] lg:grid-cols-[minmax(0,1fr)_560px] lg:gap-16">
      <div>
        <h1 className="enter text-[42px] font-bold leading-[1.04] tracking-[-0.022em] md:text-[60px]" style={enter(0)}>
          A menu bar toolbox for the Mac
        </h1>
        <p className="enter mt-6 max-w-[30em] text-[19px] leading-[1.5] text-ink-2 md:text-[21px]" style={enter(1)}>
          Capture and record the screen, pick text and colors, download and convert video and images,
          keep the Mac awake. Seventeen tools in one panel, built on what macOS already does.
        </p>
        <div className="enter mt-8" style={enter(2)}>
          <DownloadButtons />
        </div>
        <p className="enter mt-5 text-[14px] text-muted-foreground" style={enter(3)}>
          Free and open source · Mac with Apple silicon · macOS 14 or later
        </p>
      </div>

      <div className="enter desk relative overflow-hidden rounded-[20px] pb-2" style={enter(2)}>
        <MenuBarStrip />
        <div className="drop relative ml-auto mr-4 mt-3 w-[380px] max-w-[calc(100%-32px)] sm:mr-6">
          {/* The popover's arrow, pointing at the knife in the menu bar. */}
          <svg aria-hidden viewBox="0 0 20 10" className="absolute -top-[9px] right-[24px] z-10 h-[10px] w-5 text-[#f8f8f8]">
            <path d="M0 10 L8.6 1.2 Q10 0 11.4 1.2 L20 10 Z" fill="currentColor" />
          </svg>
          <PanelDemo onTool={setShown} />
          <div className="mt-4 min-h-[4.4em] px-1 text-[14px] leading-[1.45] text-white/75" aria-live="polite">
            <AnimatePresence mode="wait" initial={false}>
              <motion.p
                key={shown?.id ?? "none"}
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                exit={{ opacity: 0, transition: spring.fast.exit }}
                transition={spring.fast}
              >
                {shown ? (
                  <><span className="font-semibold text-white">{shown.name}.</span> {shown.help}</>
                ) : (
                  "The real panel’s layout and icons. Switch tabs, point at a tool to read what it does."
                )}
              </motion.p>
            </AnimatePresence>
          </div>
        </div>
      </div>
    </Container>
  );
}

// MARK: Capture

const MATRIX = [
  { row: "Area", ids: ["zone", "clip", "video-zone"] },
  { row: "Window", ids: ["window", "clip-window", "video-window"] },
  { row: "Screen", ids: ["screen", "clip-screen", "video-screen"] },
];

function CaptureSection() {
  return (
    <Section id="tools" ground>
      <div className="grid grid-cols-1 items-center gap-14 lg:grid-cols-[minmax(0,1fr)_minmax(0,480px)] lg:gap-20">
        <div>
          <Heading
            title="Capture, copy or record the screen"
            lead={<>Pick an area in two clicks, with a loupe to aim, or click a window. Then macOS’s own thumbnail
              takes over: click it to mark up, crop or trim, as after ⇧⌘4.</>}
          />
          <div className="mt-10 flex flex-wrap items-center gap-x-5 gap-y-3">
            <img src={img("shots/recording-hud.png")} alt="The recording capsule: a red dot, the elapsed time and a Stop button"
              width={164} height={39} className="h-[39px] w-[164px] rounded-full" />
            <p className="max-w-[24em] text-[16px] leading-[1.5] text-muted-foreground">
              Recordings stop from this capsule or from the menu bar. Clicks can show in the video.
            </p>
          </div>
        </div>

        <table className="w-full border-collapse text-left">
          <caption className="sr-only">The nine capture tools</caption>
          <thead>
            <tr className="text-[14px] text-muted-foreground">
              <td className="w-[22%]" />
              {["To a file", "To the clipboard", "As a video"].map((h) => (
                <th key={h} scope="col" className="pb-3 text-center font-medium">{h}</th>
              ))}
            </tr>
          </thead>
          <tbody>
            {MATRIX.map(({ row, ids }) => (
              <tr key={row}>
                <th scope="row" className="border-t border-border py-4 pr-2 text-[16px] font-semibold">{row}</th>
                {ids.map((id) => {
                  const t = tool(id);
                  return (
                    <td key={id} className="border-t border-border py-4 text-center">
                      <img src={img(`icons/${id}.png`)} alt={t.name} title={t.name} width={68} height={68} className="mx-auto size-[68px]" />
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </Section>
  );
}

// MARK: Pick

function ToolRow({ id, children }: { id: string; children: ReactNode }) {
  const t = tool(id);
  return (
    <div className="flex gap-4 border-t border-border py-6 first:border-t-0 first:pt-0">
      <img src={img(`icons/${id}.png`)} alt="" width={56} height={56} className="-mt-1 size-14 shrink-0" />
      <div>
        <h3 className="text-[19px] font-semibold tracking-[-0.01em]">{t.name}</h3>
        <p className="mt-1 max-w-[30em] text-[16px] leading-[1.55] text-muted-foreground">{children}</p>
      </div>
    </div>
  );
}

function PickSection() {
  return (
    <Section>
      <div className="grid grid-cols-1 items-center gap-14 lg:grid-cols-[minmax(0,1fr)_380px] lg:gap-20">
        <div>
          <Heading title="Pick text and colors off the screen" />
          <div className="mt-10">
            <ToolRow id="text-zone">
              Select an area: its text goes to the clipboard. macOS reads it on the Mac itself, offline.
            </ToolRow>
            <ToolRow id="color-picker">
              Click any pixel. Its code is copied in your format, and the window shows it in HEX, RGB, HSL, HSB,
              CMYK and OKLCH, with harmonies, tones, WCAG contrast and a history.
            </ToolRow>
          </div>
        </div>
        <div className="mx-auto w-full max-w-[380px] lg:mx-0">
          <ColorWindow />
        </div>
      </div>
    </Section>
  );
}

// MARK: Media

function MediaSection() {
  return (
    <Section ground>
      <div className="grid grid-cols-1 items-center gap-14 lg:grid-cols-[minmax(0,1fr)_minmax(0,520px)] lg:gap-20">
        <div>
          <Heading
            title="Download and convert video and images"
            lead="Each tool is a small app with its own Dock icon. Drop files or links on the icon: it works in the background, shows its progress on the icon, then quits."
          />
          <div className="mt-10">
            <ToolRow id="download-video">
              Paste, drop or copy a link. Best quality up to 4K, audio only, subtitles and playlists, with yt-dlp inside.
            </ToolRow>
            <ToolRow id="convert-video">
              MP4 in H.264 or HEVC, or MOV ProRes, from 4K down to 480p, on the Mac’s hardware encoders.
            </ToolRow>
            <ToolRow id="convert-image">
              HEIC from the iPhone to JPEG, or between JPEG, PNG, HEIC and TIFF, smaller if you like. The location is removed.
            </ToolRow>
          </div>
        </div>
        <div className="desk flex flex-col items-center overflow-hidden rounded-[20px] px-6 pb-5 pt-10">
          <img src={img("shots/download-video.png")} alt="The Download Video window, waiting for a link"
            width={380} height={350} className="w-[380px] max-w-full rounded-[10px] mac-surface" />
          <div className="mt-10">
            <ToolDock />
          </div>
        </div>
      </div>
    </Section>
  );
}

// MARK: System

function SystemSection() {
  return (
    <Section>
      <div className="grid grid-cols-1 gap-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,560px)] lg:gap-20">
        <div>
          <Heading
            title="Three switches for the Mac"
            lead="One click each, in the panel’s System tab. Stay Awake and Hidden Files show their state under their name."
          />
        </div>
        <div>
          <ToolRow id="awake">Keeps the Mac and the display awake until you turn it off.</ToolRow>
          <ToolRow id="hidden">Shows or hides hidden files in the Finder, which restarts with the new setting.</ToolRow>
          <ToolRow id="sleep">Turns the display off right away.</ToolRow>
        </div>
      </div>
    </Section>
  );
}

// MARK: Privacy

function PrivacySection() {
  const facts = [
    ["One permission", "Kanif asks macOS for Screen Recording only: to capture, and to freeze the screen under the loupe."],
    ["Everything inside the app", "yt-dlp and FFmpeg ship inside Kanif, FFmpeg built from source with Apple’s frameworks only. No Homebrew, nothing installed elsewhere."],
    ["Online only when asked", "Kanif connects to download the videos you ask for and to update yt-dlp. Nothing else leaves the Mac."],
    ["Location removed", "Converted photos lose their GPS position and place names, converted videos their filming location."],
    ["Notarized", "Signed with a Developer ID and scanned by Apple before each release: macOS opens Kanif without a warning."],
    ["Open source", "Read every line, build it yourself, sign it with your own certificate."],
  ];
  return (
    <Section id="privacy" ground>
      <div className="grid grid-cols-1 gap-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,620px)] lg:gap-20">
        <div className="lg:sticky lg:top-28 lg:self-start">
          <Heading title="One permission, nothing else to install" />
        </div>
        <dl>
          {facts.map(([term, text]) => (
            <div key={term} className="grid grid-cols-1 gap-1 border-t border-border py-5 first:border-t-0 first:pt-0 sm:grid-cols-[200px_minmax(0,1fr)] sm:gap-6">
              <dt className="text-[16px] font-semibold">{term}</dt>
              <dd className="text-[16px] leading-[1.55] text-muted-foreground">{text}</dd>
            </div>
          ))}
        </dl>
      </div>
    </Section>
  );
}

// MARK: Install

const codeField = "rounded-[10px] bg-ground px-1 shadow-[inset_0_0_0_1px_var(--border)]";

function InstallSection() {
  const steps = [
    <>Download <span className="font-medium text-foreground">Kanif-{VERSION}.dmg</span>, open it and drag Kanif to Applications.</>,
    <>Open Kanif, then click the knife in the menu bar. The first capture asks for Screen Recording: turn it on, then reopen Kanif.</>,
  ];
  return (
    <Section id="install">
      <div className="grid grid-cols-1 gap-14 lg:grid-cols-[minmax(0,1fr)_minmax(0,460px)] lg:gap-20">
        <div>
          <Heading title="Install Kanif" lead="For a Mac with Apple silicon and macOS 14 Sonoma or later." />
          <ol className="mt-10 max-w-[34em]">
            {steps.map((step, i) => (
              <li key={i} className="flex gap-4 border-t border-border py-5 first:border-t-0 first:pt-0">
                <span className="flex size-7 shrink-0 items-center justify-center rounded-full bg-foreground text-[14px] font-semibold tabular-nums text-white">
                  {i + 1}
                </span>
                <p className="text-[16px] leading-[1.6] text-muted-foreground">{step}</p>
              </li>
            ))}
          </ol>
          <div className="mt-8">
            <DownloadButtons />
          </div>
        </div>
        <div>
          <h3 className="text-[19px] font-semibold tracking-[-0.01em]">Build it yourself</h3>
          <p className="mt-2 text-[16px] leading-[1.55] text-muted-foreground">
            With Xcode 26, in the <a href={REPO_URL} className="text-foreground underline decoration-black/25 underline-offset-[3px] transition-colors hover:decoration-foreground">repository</a>.
            The first script makes a signing certificate once, so macOS keeps the permission across updates. The second builds,
            signs and installs Kanif in Applications.
          </p>
          <div className="mt-6 space-y-3 font-mono">
            <InputCopy value="./scripts/make-signing-cert.sh" className={codeField} />
            <InputCopy value="./build.sh" className={codeField} />
          </div>
        </div>
      </div>
    </Section>
  );
}

// MARK: Footer

function Footer() {
  return (
    <footer className="border-t border-border bg-ground py-12">
      <Container className="flex flex-col gap-6 text-[14px] text-muted-foreground md:flex-row md:items-start md:justify-between">
        <div className="flex items-start gap-3">
          <img src={img("icons/kanif.png")} alt="" width={36} height={36} className="size-9" />
          <div>
            <p className="font-semibold text-foreground">Kanif {VERSION}</p>
            <p>Kanif comes from <i>canif</i>, French for pocket knife.</p>
          </div>
        </div>
        <div className="flex gap-6">
          <a href={REPO_URL} className="transition-colors hover:text-foreground">Source</a>
          <a href={DOWNLOAD_URL} className="transition-colors hover:text-foreground">Releases</a>
        </div>
        <p className="max-w-[26em] md:text-right">
          Includes yt-dlp and FFmpeg. Mac and macOS are trademarks of Apple Inc. Kanif is not affiliated with Apple.
        </p>
      </Container>
    </footer>
  );
}
