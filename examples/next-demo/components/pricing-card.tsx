import Link from "next/link";
import { Badge } from "@/components/ui/badge";
import { buttonVariants } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardFooter,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { cn } from "@/lib/utils";

type PricingCardProps = {
  name: string;
  description: string;
  price: string;
  features: string[];
  highlighted?: boolean;
};

export function PricingCard({
  name,
  description,
  price,
  features,
  highlighted = false,
}: PricingCardProps) {
  return (
    <Card className={cn(highlighted && "ring-2 ring-primary")}>
      <CardHeader>
        <div className="flex items-center justify-between gap-2">
          <CardTitle>{name}</CardTitle>
          {highlighted ? <Badge>Mest valgt</Badge> : null}
        </div>
        <CardDescription>{description}</CardDescription>
      </CardHeader>
      <CardContent className="flex flex-1 flex-col gap-6">
        <p className="text-3xl font-semibold tracking-tight">
          {price}
          <span className="text-base font-normal text-muted-foreground">
            {" "}kr./måned
          </span>
        </p>
        <ul className="flex flex-col gap-2 text-base">
          {features.map((feature) => (
            <li key={feature} className="flex gap-2">
              <span aria-hidden="true" className="text-primary">
                ✓
              </span>
              {feature}
            </li>
          ))}
        </ul>
      </CardContent>
      <CardFooter>
        <Link
          href="/login"
          className={cn(
            buttonVariants({ variant: highlighted ? "default" : "outline" }),
            "w-full"
          )}
        >
          Vælg {name}
        </Link>
      </CardFooter>
    </Card>
  );
}
