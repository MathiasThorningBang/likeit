import Link from "next/link";
import { buttonVariants } from "@/components/ui/button";

export default function MarketingLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <div className="flex min-h-full flex-1 flex-col">
      <header className="border-b">
        <div className="mx-auto flex w-full max-w-5xl items-center justify-between gap-4 px-4 py-4">
          <Link href="/" className="flex items-center gap-2 font-semibold">
            <span
              aria-hidden="true"
              className="flex size-7 items-center justify-center rounded-md bg-primary text-sm text-primary-foreground"
            >
              T
            </span>
            Tidsrum
          </Link>
          <nav aria-label="Hovedmenu" className="flex items-center gap-2">
            <Link
              href="/pricing"
              className={buttonVariants({ variant: "ghost" })}
            >
              Priser
            </Link>
            <Link href="/login" className={buttonVariants({ variant: "outline" })}>
              Log ind
            </Link>
          </nav>
        </div>
      </header>

      <main className="flex-1">{children}</main>

      <footer className="border-t">
        <div className="mx-auto flex w-full max-w-5xl flex-col gap-2 px-4 py-8 text-base text-muted-foreground sm:flex-row sm:items-center sm:justify-between">
          <p>Tidsrum er et demoprodukt. Alle navne og tal er fiktive.</p>
          <p>© 2026 Tidsrum</p>
        </div>
      </footer>
    </div>
  );
}
