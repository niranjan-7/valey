export function Mark({ size = 28 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 32 32" aria-hidden="true">
      <path
        d="M16 2.5 4.5 6.7v8.1c0 6.7 4.6 11.7 11.5 14.7 6.9-3 11.5-8 11.5-14.7V6.7L16 2.5Z"
        fill="#38BDF8"
      />
      <circle cx="16" cy="13.2" r="3.2" fill="#090D16" />
      <path d="M14.6 15.5h2.8l.9 6.2h-4.6l.9-6.2Z" fill="#090D16" />
    </svg>
  );
}
