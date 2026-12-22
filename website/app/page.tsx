import { Hero } from "@/components/Hero";
import { Faq } from "@/components/Faq";
import { Everything, Offline, Setup } from "@/components/Extras";
import { Mark } from "@/components/Mark";
import { Phone, ProofScreen, RadarScreen, ScanScreen, WalletScreen } from "@/components/Phone";
import { site } from "@/lib/site";

function KeyDiagram() {
  const left = [
    { y: 30, t: "Passcode" },
    { y: 120, t: "24-word recovery code" },
    { y: 210, t: "Fingerprint (optional)" },
  ];
  return (
    <svg
      className="keys-svg"
      viewBox="0 0 640 290"
      role="img"
      aria-label="Your passcode, your recovery code and your fingerprint each unlock one key. That key unlocks your encrypted vault."
    >
      {left.map((l) => (
        <g key={l.t}>
          <rect x="0" y={l.y} width="250" height="56" rx="14" className="k-box" />
          <text x="20" y={l.y + 35} className="k-text">
            {l.t}
          </text>
          <path d={`M250 ${l.y + 28} C 300 ${l.y + 28}, 300 145, 350 145`} className="k-line" />
        </g>
      ))}
      <circle cx="378" cy="145" r="30" className="k-node" />
      <path d="M408 145 H 450" className="k-line" />
      <rect x="450" y="105" width="190" height="80" rx="16" className="k-vault" />
      <text x="470" y="140" className="k-text k-strong">
        Your vault
      </text>
      <text x="470" y="166" className="k-small">
        AES-256-GCM
      </text>
    </svg>
  );
}

export default function Home() {
  return (
    <main>
      <Hero />

      <section className="strip" aria-label="At a glance">
        <ul>
          <li>Works offline</li>
          <li>No account</li>
          <li>No ads</li>
          <li>AES-256 encrypted</li>
          <li>Android 11+</li>
        </ul>
      </section>

      <Setup />

      <section className="relief paper">
        <div className="wrap split">
          <div>
            <h2>Right now your card details are scattered.</h2>
            <p>
              Numbers in a notes app. Netbanking logins in a chat with yourself. The email that
              proves your card is free for life, buried somewhere in your inbox. Valey puts all of
              it behind one lock, on your phone.
            </p>
          </div>
          <ul className="scatter" aria-label="Where it all lives today">
            <li>Card number in Notes</li>
            <li>Login in WhatsApp</li>
            <li>Approval email in Gmail</li>
            <li>Fee waiver as a screenshot</li>
          </ul>
        </div>
      </section>

      <section className="features paper">
        <div className="wrap">
          <article className="feature">
            <div className="feature-text">
              <h2>Add a card by pointing your camera at it.</h2>
              <p>
                Valey reads the card on your phone and accepts the number only after several camera
                frames agree and the check digit adds up. Nothing is saved or sent. The CVV is never
                scanned: you type it.
              </p>
              <p className="note">Can&rsquo;t scan? Pick a photo or type it in.</p>
            </div>
            <Phone label="The card scanner with a frame and a checklist for number, expiry and name">
              <ScanScreen />
            </Phone>
          </article>

          <article className="feature flip">
            <div className="feature-text">
              <h2>Keep the proof with the card.</h2>
              <p>
                Attach the approval email, the fee waiver and the application form to the card they
                belong to. PDFs and images open inside Valey, so a decrypted copy never lands in
                your gallery or downloads.
              </p>
            </div>
            <Phone label="A card with three attached proof documents">
              <ProofScreen />
            </Phone>
          </article>

          <article className="feature">
            <div className="feature-text">
              <h2>Hear about an expiry before it costs you.</h2>
              <p>
                Reminders arrive 30 days, 7 days and on the day. The lock screen says only that a
                card in your vault expires, never which card or which digits.
              </p>
            </div>
            <Phone label="The expiry radar listing cards by how soon they expire">
              <RadarScreen />
            </Phone>
          </article>

          <article className="feature flip">
            <div className="feature-text">
              <h2>Banks, grouped the way your bank does it.</h2>
              <p>
                Pick your bank from a built-in list, then keep its accounts, netbanking logins and
                cards together. Fields follow your region: IFSC and UPI, routing and ACH, sort code
                or IBAN.
              </p>
              <p className="note">
                If your wallet goes missing, one tap lists every card with a button to dial that
                bank&rsquo;s helpline.
              </p>
            </div>
            <Phone label="The wallet view with stacked cards">
              <WalletScreen />
            </Phone>
          </article>
        </div>
      </section>

      <Everything />

      <Offline />

      <section className="security ink" id="security">
        <div className="wrap">
          <h2>Three ways in. One key. Your phone only.</h2>
          <p className="sec-lede">
            Valey encrypts everything with one random key. Each way of unlocking only opens that
            key, so changing your passcode never means re-encrypting your data.
          </p>
          <KeyDiagram />
          <dl className="facts">
            <div>
              <dt>Wrong guesses cost time.</dt>
              <dd>
                Five wrong passcodes start a one-hour wait that grows to days. Changing the
                phone&rsquo;s date doesn&rsquo;t shorten it. You can also let the vault erase
                itself after 30 wrong tries.
              </dd>
            </div>
            <div>
              <dt>It locks itself.</dt>
              <dd>
                20 seconds after you leave the app unless you pick longer, and every open screen
                closes with it.
              </dd>
            </div>
            <div>
              <dt>Nothing leaks sideways.</dt>
              <dd>
                No screenshots or screen recording in release builds. Copied card numbers are
                hidden from clipboard previews and wiped after 30 seconds.
              </dd>
            </div>
            <div>
              <dt>Backup is yours.</dt>
              <dd>
                Save one encrypted file wherever you like, and restoring always asks for your
                passcode. Automatic backup to a hidden folder in your own Google Drive is coming in
                the next release; Google will only ever store scrambled bytes.
              </dd>
            </div>
          </dl>
        </div>
      </section>

      <section className="limits paper" id="limits">
        <div className="wrap split">
          <div>
            <h2>What Valey does not protect you from.</h2>
            <p>
              This is a beta and it has not had an independent security review. We would rather you
              know the limits than find them out later.
            </p>
          </div>
          <ul className="limit-list">
            <li>
              <b>A compromised phone.</b> If malware or someone with full control owns your phone,
              no app can promise safety.
            </li>
            <li>
              <b>A weak passcode.</b> If someone gets your backup file, they can try passcodes
              offline. A long passcode matters.
            </li>
            <li>
              <b>Some details aren&rsquo;t encrypted on the phone yet.</b> Bank names, card
              nicknames, expiry month and year, and document titles are stored readable. Numbers,
              CVVs, logins and files are encrypted.
            </li>
            <li>
              <b>Losing both the passcode and the recovery code.</b> Nobody can recover your vault,
              by design.
            </li>
          </ul>
        </div>
      </section>

      <section className="faq-section paper" id="faq">
        <div className="wrap narrow">
          <h2>Questions</h2>
          <Faq />
        </div>
      </section>

      <section className="download ink" id="download">
        <div className="wrap split">
          <div>
            <p className="beta-pill">Beta</p>
            <h2>Get Valey {site.version}.</h2>
            <p className="sec-lede">
              A signed APK for Android 11 or newer. This beta hasn&rsquo;t had an independent
              security review, so keep your 24 words written down somewhere safe.
            </p>
            <a className="btn btn-primary" href={site.downloadUrl}>
              Download APK
            </a>
            <p className="hash">
              Verify the APK against the{" "}
              <a href={site.checksumsUrl}>SHA-256 checksums</a> published with each release.
            </p>
          </div>
          <ol className="steps">
            <li>Download the APK on your phone.</li>
            <li>Allow installs from your browser or Files app when Android asks.</li>
            <li>Open Valey, set a passcode and write down your 24 words.</li>
          </ol>
        </div>
      </section>

      <footer className="footer ink">
        <div className="wrap foot">
          <a className="brand" href="#top">
            <Mark size={24} />
            <span>Valey</span>
          </a>
          <p>Built by {site.developer}</p>
          <p>
            <a href={site.threatModelUrl}>Limits</a>
            <a href={site.securityUrl}>Report a vulnerability</a>
            <a href={site.feedbackUrl}>Feedback</a>
          </p>
        </div>
      </footer>
    </main>
  );
}
