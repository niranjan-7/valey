// Setup, the "everything else" grid and the offline section.
// Claim rules for this page are in docs/PLAN.md, section 11d.

const steps: [string, string][] = [
  [
    "Set a passcode",
    "No sign-up, email or phone number. Write down the 24 recovery words Valey shows you.",
  ],
  [
    "Add your first card",
    "Point the camera at it, check what Valey read and type the CVV. \u201cSave and add another\u201d keeps you going.",
  ],
  [
    "Turn on your fingerprint",
    "Optional. After that, one touch opens the vault.",
  ],
];

export function Setup() {
  return (
    <section className="setup ink" id="setup">
      <div className="wrap">
        <h2>Set up once. Then it stays out of your way.</h2>
        <ol className="setup-steps">
          {steps.map(([title, text]) => (
            <li key={title}>
              <h3>{title}</h3>
              <p>{text}</p>
            </li>
          ))}
        </ol>
      </div>
    </section>
  );
}

const extras: [string, string][] = [
  ["Swipe to copy or call", "Swipe a card to copy its number or CVV, or to ring the bank\u2019s card-block line."],
  ["Fingerprint before secrets", "CVV, ATM PIN and netbanking passwords ask who you are before they show or copy."],
  ["Find it fast", "Search by name or last four digits, sort by expiry, and pin the cards you use most."],
  ["Every kind of card", "Credit, debit, gift, forex and other, with 58 card styles or your own colour."],
  ["50+ banks built in", "Banks for India, the US, the UK and Europe, and you can add your own."],
  ["One-file backup", "Save the whole vault as one encrypted file and keep it wherever you like."],
  ["Lost-wallet mode", "All your cards in one list, each with a button to dial that bank."],
  ["Locks when you leave", "After 20 seconds, 1 minute or 5 minutes. You choose."],
  ["Clipboard cleans itself", "Copied details are wiped after 30 seconds."],
];

export function Everything() {
  return (
    <section className="everything paper" id="features">
      <div className="wrap">
        <h2>And the small things you do every week.</h2>
        <ul className="extra-grid">
          {extras.map(([title, text]) => (
            <li key={title}>
              <h3>{title}</h3>
              <p>{text}</p>
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}

export function Offline() {
  return (
    <section className="offline ink" id="offline">
      <div className="wrap split">
        <div>
          <h2>Offline is how it works, not a setting.</h2>
          <p className="sec-lede">
            There is no Valey server to sign in to or sync with. Switch on aeroplane mode and your
            cards, proofs, reminders and card scanning are all still there.
          </p>
        </div>
        <dl className="net">
          <div>
            <dt>Stays on your phone</dt>
            <dd>Card numbers, CVVs, PINs, logins, documents, camera frames and the text read from them.</dd>
          </div>
          <div>
            <dt>Leaves only when you send it</dt>
            <dd>A backup file or card export you choose to save or share, always encrypted.</dd>
          </div>
          <div>
            <dt>The one exception</dt>
            <dd>
              The card scanner uses Google&rsquo;s ML Kit, which sends Google usage and
              performance figures such as phone model and speed. Never your card or its image.
            </dd>
          </div>
        </dl>
      </div>
    </section>
  );
}
