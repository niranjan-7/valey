"use client";

import { useState } from "react";
import { AnimatePresence, motion } from "framer-motion";

const items: [string, string][] = [
  [
    "What if I forget my passcode?",
    "Use your 24-word recovery code to set a new one. If you lose both the passcode and the recovery code, nobody can open your vault, including the developer.",
  ],
  [
    "Can anyone at Valey see my data?",
    "No. There is no Valey server and no account. Your vault is encrypted on your phone with a random 256-bit key before anything is saved or backed up.",
  ],
  [
    "Does it work offline?",
    "Yes. Your vault, reminders and card scanning all work with the internet off. Optional backup to your own Google Drive is coming in the next release.",
  ],
  [
    "Does anything go over the internet?",
    "Not your vault. The card scanner is Google\u2019s ML Kit, which reads the card on your phone but sends Google usage and performance figures, such as phone model and speed. It does not send the image or the text it reads.",
  ],
  [
    "How do I move to a new phone?",
    "Save an encrypted backup file, copy it across and import it. You will need the passcode or recovery code it was made with.",
  ],
  [
    "Has it been independently audited?",
    "Not yet. That is why this is a beta. The limits section above lists what Valey does and doesn\u2019t protect against, and an independent review is planned.",
  ],
  [
    "How do I install the beta?",
    "Download the APK, tap it, and allow installs from your browser or Files app when Android asks. Then open Valey, set a passcode and write down your 24 words.",
  ],
  [
    "Why Android only?",
    "Valey uses the phone\u2019s secure hardware for fingerprint unlock and a few Android-specific protections. iPhone is not planned right now.",
  ],
];

export function Faq() {
  const [open, setOpen] = useState<number | null>(0);
  return (
    <div className="faq">
      {items.map(([q, a], i) => {
        const isOpen = open === i;
        return (
          <div className="faq-item" key={q}>
            <h3>
              <button
                aria-expanded={isOpen}
                aria-controls={`faq-${i}`}
                onClick={() => setOpen(isOpen ? null : i)}
              >
                <span>{q}</span>
                <span className={`faq-icon${isOpen ? " is-open" : ""}`} aria-hidden />
              </button>
            </h3>
            <AnimatePresence initial={false}>
              {isOpen && (
                <motion.div
                  id={`faq-${i}`}
                  role="region"
                  initial={{ height: 0, opacity: 0 }}
                  animate={{ height: "auto", opacity: 1 }}
                  exit={{ height: 0, opacity: 0 }}
                  transition={{ duration: 0.22, ease: [0.2, 0.7, 0.2, 1] }}
                  style={{ overflow: "hidden" }}
                >
                  <p>{a}</p>
                </motion.div>
              )}
            </AnimatePresence>
          </div>
        );
      })}
    </div>
  );
}
