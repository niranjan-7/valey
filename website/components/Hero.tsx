"use client";

import dynamic from "next/dynamic";
import { useEffect, useRef } from "react";
import { motion, useReducedMotion, useScroll, useTransform } from "framer-motion";
import { site } from "@/lib/site";
import { Mark } from "./Mark";

/** Shown while the 3D scene loads: a still render of the same cards (made in Blender). */
function FlatCards() {
  return (
    <div className="flat-cards" aria-hidden>
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src="/hero-fan.webp" alt="" width={1400} height={900} />
    </div>
  );
}

const Scene = dynamic(() => import("./Scene"), {
  ssr: false,
  loading: () => <FlatCards />,
});

export function Hero() {
  const ref = useRef<HTMLElement>(null);
  const pointer = useRef({ x: 0, y: 0 });
  const reduced = useReducedMotion() ?? false;
  const { scrollYProgress } = useScroll({
    target: ref,
    offset: ["start start", "end end"],
  });
  const caption = useTransform(scrollYProgress, [0.55, 0.85], [0, 1]);

  useEffect(() => {
    const move = (e: PointerEvent) => {
      pointer.current = {
        x: (e.clientX / window.innerWidth) * 2 - 1,
        y: (e.clientY / window.innerHeight) * 2 - 1,
      };
    };
    window.addEventListener("pointermove", move, { passive: true });
    return () => window.removeEventListener("pointermove", move);
  }, []);

  return (
    <header ref={ref} className={`hero${reduced ? " hero-still" : ""}`}>
      <div className="hero-pin">
        <Scene progress={scrollYProgress} pointer={pointer} still={reduced} />
        <nav className="nav" aria-label="Main">
          <a className="brand" href="#top">
            <Mark />
            <span>Valey</span>
          </a>
          <div className="nav-links">
            <a href="#features">Features</a>
            <a href="#offline">Offline</a>
            <a href="#security">Security</a>
            <a href="#limits">Limits</a>
            <a href="#faq">FAQ</a>
            <a className="nav-cta" href="#download">
              Download
            </a>
          </div>
        </nav>

        <div className="hero-grid" id="top">
          <div className="hero-copy">
            <p className="beta-pill">v{site.version} for Android 11+</p>
            <h1>The offline vault for your cards, banks and proofs.</h1>
            <p className="lede">
              Scan a card, attach the approval email, get told before it
              expires. Everything is encrypted on your phone. No account to
              create, and it works with the internet off.
            </p>
            <div className="actions">
              <a className="btn btn-primary" href={site.downloadUrl}>
                Download for Android
              </a>
              <a className="btn btn-text" href="#features">
                See what it does
              </a>
            </div>
          </div>

          <div className="hero-scene">
            <motion.p className="hero-caption" style={{ opacity: reduced ? 1 : caption }}>
              Everything in one place, and that place is your phone.
            </motion.p>
          </div>
        </div>
      </div>
    </header>
  );
}
