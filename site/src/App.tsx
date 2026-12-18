import type { ReactNode } from "react";
import { Button } from "@/components/ui/button";
import { InputCopy } from "@/components/ui/input-copy";
import { Hero } from "@/components/hero";
import { CopyAreaStory } from "@/stories/copy-area";
import { ColorPickerStory } from "@/stories/color-picker";
import { DownloadVideoStory } from "@/stories/download-video";
import { Catalogue } from "@/components/catalogue";
import { DOWNLOAD_URL, REPO_URL, VERSION, img } from "@/content";
import { cn } from "@/lib/utils";

export default function App() {
  return (
    <>
      <a href="#main" className="sr-only focus:not-sr-only focus:fixed focus:left-4 focus:top-4 focus:z-50 focus:rounded-md focus:bg-white focus:px-3 focus:py-2">
        Skip to content
      </a>
      <Nav />
      <main id="main">
        <Hero />
        <CopyAreaStory />
        <ColorPickerStory />
        <DownloadVideoStory />
        <Catalogue />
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

// MARK: Privacy

function PrivacySection() {
  const facts = [
    ["Two permissions", "Screen Recording, to capture and to freeze the screen under the loupe. Accessibility, for Scrolling Capture only: to scroll a window by itself."],
    ["Your browser, only when asked", "For a site that wants an account, Kanif copies that site’s cookies from your browser when you ask, never your passwords. With Chrome, macOS asks once to let Kanif use its cookie key."],
    ["Everything inside the app", "yt-dlp, gallery-dl and FFmpeg ship inside Kanif, FFmpeg built from source with Apple’s frameworks and LAME only. No Homebrew, nothing installed elsewhere."],
    ["Online only when asked", "Kanif connects to download the videos, sounds and images you ask for and to update yt-dlp. Nothing else leaves the Mac."],
    ["Location removed", "Converted photos lose their GPS position and place names, converted videos their filming location."],
    ["Notarized", "Signed with a Developer ID and scanned by Apple before each release: macOS opens Kanif without a warning."],
    ["Open source", "Read every line, build it yourself, sign it with your own certificate."],
  ];
  return (
    <Section id="privacy" ground>
      <div className="grid grid-cols-1 gap-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,620px)] lg:gap-20">
        <div className="lg:sticky lg:top-28 lg:self-start">
          <Heading title="Two permissions, nothing else to install" />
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
