import type { ReactNode } from "react";

export function Phone({ children, label }: { children: ReactNode; label: string }) {
  return (
    <div className="phone" role="img" aria-label={label}>
      <div className="phone-screen">
        <div className="phone-notch" />
        {children}
      </div>
    </div>
  );
}

const CARD_COLORS = [
  ["#3B82F6", "#1E3A8A"],
  ["#7C5CD6", "#40308A"],
  ["#2FA36B", "#14614A"],
  ["#F2A33A", "#B45F16"],
];

// Screens are drawn in HTML for now. Swap for real device screenshots later.
export function WalletScreen() {
  return (
    <div className="scr">
      <div className="scr-bar">
        <span className="dot-logo" />
        <span className="scr-title">Valey</span>
      </div>
      <div className="scr-stack">
        {CARD_COLORS.map(([a, b], i) => (
          <div
            key={i}
            className="mini-card"
            style={{
              background: `linear-gradient(135deg, ${a}, ${b})`,
              top: `${i * 46}px`,
              zIndex: i,
            }}
          >
            <span>•••• {["3306", "9127", "4821", "7745"][i]}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

export function ScanScreen() {
  return (
    <div className="scr scr-dark">
      <div className="scan-frame">
        <span className="corner tl" />
        <span className="corner tr" />
        <span className="corner bl" />
        <span className="corner br" />
      </div>
      <ul className="checks">
        <li className="on">Number</li>
        <li className="on">Expiry</li>
        <li>Name</li>
      </ul>
    </div>
  );
}

export function ProofScreen() {
  return (
    <div className="scr">
      <div className="mini-card flat" style={{ background: "linear-gradient(135deg,#7C5CD6,#40308A)" }}>
        <span>•••• 9127</span>
      </div>
      <p className="scr-h">Proofs</p>
      <div className="doc-row"><i className="doc" />Lifetime-free approval.pdf</div>
      <div className="doc-row"><i className="doc" />Fee waiver email.png</div>
      <div className="doc-row"><i className="doc" />Application form.pdf</div>
    </div>
  );
}

export function RadarScreen() {
  const rows: [string, string, string][] = [
    ["Travel", "Expires in 24 days", "warn"],
    ["Forex", "Expires in 3 months", ""],
    ["Everyday", "Expires in 11 months", ""],
  ];
  return (
    <div className="scr">
      <p className="scr-h">Expiry radar</p>
      {rows.map(([n, d, w]) => (
        <div key={n} className={`radar-row ${w}`}>
          <b>{n}</b>
          <span>{d}</span>
        </div>
      ))}
      <div className="notif">
        <b>Valey</b>
        <span>A card in your vault expires soon.</span>
      </div>
    </div>
  );
}
