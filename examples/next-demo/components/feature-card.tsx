import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

type FeatureCardProps = {
  title: string;
  children: React.ReactNode;
};

export function FeatureCard({ title, children }: FeatureCardProps) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>{title}</CardTitle>
      </CardHeader>
      <CardContent>
        <p className="text-base text-muted-foreground">{children}</p>
      </CardContent>
    </Card>
  );
}
