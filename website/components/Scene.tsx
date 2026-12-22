"use client";

import { Canvas, useFrame, useThree } from "@react-three/fiber";
import { useGLTF } from "@react-three/drei";
import * as THREE from "three";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
import { Suspense, useEffect, useMemo, useRef } from "react";
import type { MotionValue } from "framer-motion";

// Modelled in Blender (see website/blender/): rounded, bevelled body, a raised
// gold chip and contactless mark. The body's front face takes the texture below.
const CARD_MODEL = "/models/card.glb";

type Look = { a: string; b: string; label: string; last4: string; net: string };

const LOOKS: Look[] = [
  { a: "#3B82F6", b: "#1E3A8A", label: "Travel", last4: "3306", net: "VISA" },
  { a: "#7C5CD6", b: "#40308A", label: "Lifetime free", last4: "9127", net: "RuPay" },
  { a: "#2FA36B", b: "#14614A", label: "Everyday", last4: "4821", net: "VISA" },
  { a: "#F2A33A", b: "#B45F16", label: "Forex", last4: "7745", net: "MASTERCARD" },
  { a: "#F0585C", b: "#9B2349", label: "Rewards", last4: "1058", net: "AMEX" },
];

function makeTexture(look: Look) {
  const w = 1024;
  const h = 646;
  const c = document.createElement("canvas");
  c.width = w;
  c.height = h;
  const g = c.getContext("2d")!;
  const r = 56;
  g.beginPath();
  g.roundRect(0, 0, w, h, r);
  g.clip();
  const grad = g.createLinearGradient(0, 0, w, h);
  grad.addColorStop(0, look.a);
  grad.addColorStop(1, look.b);
  g.fillStyle = grad;
  g.fillRect(0, 0, w, h);
  const sheen = g.createRadialGradient(w * 0.85, -h * 0.1, 10, w * 0.85, -h * 0.1, w * 0.8);
  sheen.addColorStop(0, "rgba(255,255,255,0.35)");
  sheen.addColorStop(1, "rgba(255,255,255,0)");
  g.fillStyle = sheen;
  g.fillRect(0, 0, w, h);
  // The chip and contactless mark are real geometry in the model.
  g.fillStyle = "#fff";
  g.font = "600 54px 'Figtree', system-ui, sans-serif";
  g.fillText(look.label, 70, 118);
  g.font = "500 62px 'Figtree', system-ui, sans-serif";
  g.fillText(`••••  ••••  ••••  ${look.last4}`, 70, 430);
  g.font = "500 34px 'Figtree', system-ui, sans-serif";
  g.fillStyle = "rgba(255,255,255,0.8)";
  g.fillText("YOUR NAME", 70, 560);
  g.textAlign = "right";
  g.font = "700 44px 'Figtree', system-ui, sans-serif";
  g.fillStyle = "#fff";
  g.fillText(look.net, w - 70, 560);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 8;
  t.flipY = false; // glTF UVs start at the top-left
  return t;
}

/** Soft studio reflections so the clear coat and gold chip have something to mirror. */
function Studio() {
  const gl = useThree((s) => s.gl);
  const scene = useThree((s) => s.scene);
  const invalidate = useThree((s) => s.invalidate);
  useEffect(() => {
    const pmrem = new THREE.PMREMGenerator(gl);
    const env = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
    scene.environment = env;
    scene.environmentIntensity = 0.55;
    invalidate();
    return () => {
      scene.environment = null;
      env.dispose();
      pmrem.dispose();
    };
  }, [gl, scene, invalidate]);
  return null;
}

/** One card: a clone of the model whose front face carries this card's texture. */
function useCardModel(texture: THREE.Texture) {
  const { scene } = useGLTF(CARD_MODEL, false);
  return useMemo(() => {
    const root = scene.clone(true);
    root.traverse((o) => {
      const mesh = o as THREE.Mesh;
      if (!mesh.isMesh) return;
      const mat = mesh.material as THREE.MeshStandardMaterial;
      if (mat.name === "CardFront") {
        mesh.material = new THREE.MeshPhysicalMaterial({
          map: texture,
          roughness: 0.42,
          metalness: 0.1,
          clearcoat: 1,
          clearcoatRoughness: 0.26,
        });
      } else {
        mesh.material = mat.clone();
      }
    });
    return root;
  }, [scene, texture]);
}

function Card({ texture }: { texture: THREE.Texture }) {
  const model = useCardModel(texture);
  return <primitive object={model} />;
}

useGLTF.preload(CARD_MODEL, false);

type Pointer = { current: { x: number; y: number } };

function Cards({
  progress,
  pointer,
  still,
}: {
  progress: MotionValue<number>;
  pointer: Pointer;
  still: boolean;
}) {
  const root = useRef<THREE.Group>(null);
  const items = useRef<(THREE.Group | null)[]>([]);
  const viewport = useThree((s) => s.viewport);
  const size = useThree((s) => s.size);
  const textures = useMemo(() => LOOKS.map(makeTexture), []);
  const n = LOOKS.length;

  useFrame((state, dt) => {
    const p = still ? 0 : THREE.MathUtils.clamp(progress.get(), 0, 1);
    const t = state.clock.elapsedTime;
    const fan = 1 - p;
    for (let i = 0; i < n; i++) {
      const g = items.current[i];
      if (!g) continue;
      const k = i - (n - 1) / 2;
      const bob = still ? 0 : Math.sin(t * 0.9 + i * 1.3) * 0.04 * fan;
      g.position.x = k * 0.7 * fan;
      g.position.y = -Math.abs(k) * 0.1 * fan + i * 0.09 * p + bob;
      g.position.z = i * 0.07; // thicker than the old flat planes, so more air between cards
      g.rotation.z = -k * 0.2 * fan;
    }
    const r = root.current;
    if (r) {
      const tx = still ? 0 : -pointer.current.y * 0.3 - 0.55 * p;
      const ty = still ? 0 : pointer.current.x * 0.45;
      r.rotation.x = THREE.MathUtils.damp(r.rotation.x, tx, 4, dt);
      r.rotation.y = THREE.MathUtils.damp(r.rotation.y, ty, 4, dt);
      // Same breakpoint as the CSS two-column layout.
      const wide = size.width >= 900;
      if (wide) {
        // Desktop: fan sits in the right half of the screen, never past its edge.
        const s = Math.min(viewport.width * 0.064, viewport.height * 0.23);
        r.scale.setScalar(s);
        const half = 3.5 * s;
        const x = Math.min(viewport.width * 0.25, viewport.width * 0.5 - half - viewport.width * 0.02);
        r.position.set(x, -viewport.height * 0.02, 0);
      } else {
        // Phone: fan sits under the text.
        const s = Math.min(viewport.width * 0.15, viewport.height * 0.2);
        r.scale.setScalar(s);
        r.position.set(0, -viewport.height * 0.3, 0);
      }
    }
  });

  return (
    <group ref={root}>
      {textures.map((tex, i) => (
        <group
          key={i}
          ref={(el) => {
            items.current[i] = el;
          }}
        >
          <Card texture={tex} />
        </group>
      ))}
    </group>
  );
}

export default function Scene({
  progress,
  pointer,
  still,
}: {
  progress: MotionValue<number>;
  pointer: Pointer;
  still: boolean;
}) {
  return (
    <div className="scene-bleed">
      <Canvas
        dpr={[1, 2]}
        camera={{ position: [0, 0, 7], fov: 35 }}
        gl={{ antialias: true, alpha: true, toneMapping: THREE.NoToneMapping }}
        frameloop={still ? "demand" : "always"}
        aria-hidden
      >
        <ambientLight intensity={0.35} />
        <directionalLight position={[3, 4, 6]} intensity={2.2} />
        <directionalLight position={[-4, -1, 3]} intensity={0.8} color="#9cc4ff" />
        <Suspense fallback={null}>
          <Studio />
          <Cards progress={progress} pointer={pointer} still={still} />
        </Suspense>
      </Canvas>
    </div>
  );
}
