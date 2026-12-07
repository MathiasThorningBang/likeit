import Link from "next/link";
import { cn } from "@/lib/utils";

const navItems = [
  { label: "Oversigt", href: "/dashboard", active: true },
  { label: "Jobs", href: "/dashboard", active: false },
  { label: "Tidsregistrering", href: "/dashboard", active: false },
  { label: "Fakturering", href: "/dashboard", active: false },
  { label: "Indstillinger", href: "/settings", active: false },
];

export function AppSidebar() {
  return (
    <aside className="flex w-full flex-col gap-6 border-b bg-sidebar p-4 md:w-60 md:border-r md:border-b-0 md:p-6">
      <Link href="/" className="flex items-center gap-2 font-semibold">
        <span
          aria-hidden="true"
          className="flex size-7 items-center justify-center rounded-md bg-primary text-sm text-primary-foreground"
        >
          T
        </span>
        Tidsrum
      </Link>
      <nav aria-label="Hovedmenu" className="flex flex-col gap-1">
        {navItems.map((item) => (
          <Link
            key={item.label}
            href={item.href}
            aria-current={item.active ? "page" : undefined}
            className={cn(
              "rounded-md px-3 py-2 text-base transition-colors hover:bg-sidebar-accent hover:text-sidebar-accent-foreground",
              item.active
                ? "bg-sidebar-accent font-medium text-sidebar-accent-foreground"
                : "text-muted-foreground"
            )}
          >
            {item.label}
          </Link>
        ))}
      </nav>
    </aside>
  );
}
