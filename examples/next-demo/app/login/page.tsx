import Link from "next/link";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardFooter,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export default function LoginPage() {
  return (
    <main className="flex min-h-screen flex-1 items-center justify-center px-4 py-16">
      <Card className="w-full max-w-sm">
        <CardHeader>
          <CardTitle>Log ind på Tidsrum</CardTitle>
          <CardDescription>Brug den e-mail, du har fået tilsendt.</CardDescription>
        </CardHeader>
        <CardContent className="flex flex-col gap-4">
          <div className="flex flex-col gap-2">
            <Label htmlFor="email">E-mail</Label>
            <Input id="email" type="email" placeholder="navn@bureau.dk" autoComplete="email" />
          </div>
          <div className="flex flex-col gap-2">
            <Label htmlFor="password">Adgangskode</Label>
            <Input id="password" type="password" autoComplete="current-password" />
          </div>
          <Button className="w-full">Log ind</Button>
        </CardContent>
        <CardFooter className="flex flex-col items-start gap-2 text-base text-muted-foreground">
          <p>
            Har bureauet ikke en konto endnu?{" "}
            <Link href="/pricing" className="font-medium text-primary underline-offset-4 hover:underline">
              Se priser og start prøveperioden
            </Link>
          </p>
          <Link href="/" className="font-medium text-primary underline-offset-4 hover:underline">
            Tilbage til forsiden
          </Link>
        </CardFooter>
      </Card>
    </main>
  );
}
