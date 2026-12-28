import { PricingCard } from "@/components/pricing-card";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

const plans = [
  {
    name: "Lille",
    description: "Til bureauer med op til 10 medarbejdere.",
    price: "499",
    features: [
      "Op til 10 brugere",
      "Timeregistrering og timer",
      "Budget pr. job",
      "E-mail support på hverdage",
    ],
  },
  {
    name: "Bureau",
    description: "Til bureauer med op til 25 medarbejdere.",
    price: "1.190",
    highlighted: true,
    features: [
      "Op til 25 brugere",
      "Alt i Lille",
      "Budgetbesked ved 80 procent",
      "Eksport til faktura",
    ],
  },
  {
    name: "Stort bureau",
    description: "Til bureauer med op til 50 medarbejdere.",
    price: "2.290",
    features: [
      "Op til 50 brugere",
      "Alt i Bureau",
      "Flere afdelinger og roller",
      "Fast kontaktperson",
    ],
  },
];

const faqs = [
  {
    question: "Kan vi prøve det inden vi betaler?",
    answer:
      "Ja. Der er 30 dages prøveperiode uden binding. Du betaler først, når I har valgt en plan.",
  },
  {
    question: "Hvad sker der med timerne, hvis vi skifter plan?",
    answer:
      "Ingenting går tabt. Alle timer, jobs og budgetter bliver liggende, og du kan skifte plan når som helst.",
  },
  {
    question: "Kan freelancere logge timer?",
    answer:
      "Ja, freelancere kan få en gæsteadgang til de jobs, de er booket på. De ser ikke andre kunders data.",
  },
];

export default function PricingPage() {
  return (
    <div className="mx-auto flex w-full max-w-5xl flex-col gap-16 px-4 py-16">
      <section className="flex flex-col gap-4">
        <h1 className="text-4xl font-semibold tracking-tight">Priser</h1>
        <p className="max-w-2xl text-lg text-muted-foreground">
          Prisen følger antallet af brugere. De større planer har flere funktioner,
          og du kan skifte plan, når bureauet vokser.
        </p>
      </section>

      <section className="grid gap-4 md:grid-cols-3">
        {plans.map((plan) => (
          <PricingCard key={plan.name} {...plan} />
        ))}
      </section>

      <section className="flex flex-col gap-4">
        <h2 className="text-2xl font-semibold tracking-tight">Ofte stillede spørgsmål</h2>
        <div className="grid gap-4 md:grid-cols-3">
          {faqs.map((faq) => (
            <Card key={faq.question}>
              <CardHeader>
                <CardTitle>{faq.question}</CardTitle>
              </CardHeader>
              <CardContent>
                <p className="text-base text-muted-foreground">{faq.answer}</p>
              </CardContent>
            </Card>
          ))}
        </div>
      </section>
    </div>
  );
}
