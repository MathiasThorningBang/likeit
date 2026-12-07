import Link from "next/link";
import { buttonVariants } from "@/components/ui/button";
import { FeatureCard } from "@/components/feature-card";

export default function HomePage() {
  return (
    <>
      <section className="mx-auto flex w-full max-w-5xl flex-col gap-6 px-4 py-16 md:py-24">
        <h1 className="max-w-3xl text-4xl font-semibold tracking-tight md:text-5xl">
          Hold styr på timerne, før budgettet løber fra jer
        </h1>
        <p className="max-w-2xl text-lg text-muted-foreground">
          Tidsrum er et værktøj til timeregistrering og budgetopfølgning for
          kreative bureauer med 5 til 50 medarbejdere. Registrer tid på et
          klik, og se samme dag hvilke jobs der er tæt på grænsen.
        </p>
        <div className="flex flex-col gap-3 sm:flex-row">
          <Link href="/login" className={buttonVariants({ size: "lg" })}>
            Prøv i 30 dage
          </Link>
          <Link
            href="/pricing"
            className={buttonVariants({ size: "lg", variant: "outline" })}
          >
            Se priser
          </Link>
        </div>
      </section>

      <section className="mx-auto w-full max-w-5xl px-4 pb-16 md:pb-24">
        <div className="grid gap-4 md:grid-cols-3">
          <FeatureCard title="Timer på et klik">
            Start en timer fra menulinjen, eller før tiden ind i bulk, når ugen
            er slut. Begge dele tager under et minut.
          </FeatureCard>
          <FeatureCard title="Budget der følger med">
            Hvert job får et timebudget. Projektlederen får besked, når et job
            har brugt 80 procent, så der er tid til at tale med kunden.
          </FeatureCard>
          <FeatureCard title="Klar til faktura">
            Godkendte timer samles pr. kunde og pr. job. Fakturagrundlaget
            ligger klar, uden at I skal bede alle om at sende deres timer.
          </FeatureCard>
        </div>
      </section>
    </>
  );
}
