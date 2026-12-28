import { AppSidebar } from "@/components/app-sidebar";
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
import { Switch } from "@/components/ui/switch";

const notifications = [
  { id: "budget-80", label: "Besked når et job har brugt 80 % af budgettet", defaultChecked: true },
  { id: "weekly-summary", label: "Ugentlig opsummering på mandag morgen", defaultChecked: true },
  { id: "timer-reminder", label: "Påmindelse kl. 15, hvis ingen timer er registreret", defaultChecked: false },
];

export default function SettingsPage() {
  return (
    <div className="flex min-h-screen flex-1 flex-col md:flex-row">
      <AppSidebar current="Indstillinger" />

      <main className="flex flex-1 flex-col gap-6 p-4 md:p-8">
        <header className="flex flex-col gap-1">
          <h1 className="text-2xl font-semibold tracking-tight">Indstillinger</h1>
          <p className="text-base text-muted-foreground">Ændringer gælder for hele bureauet.</p>
        </header>

        <Card className="max-w-2xl">
          <CardHeader>
            <CardTitle>Profil</CardTitle>
            <CardDescription>Så kollegerne ved, hvem der har lavet ændringen.</CardDescription>
          </CardHeader>
          <CardContent className="grid gap-4 sm:grid-cols-2">
            <div className="flex flex-col gap-2">
              <Label htmlFor="name">Navn</Label>
              <Input id="name" defaultValue="Mette Kristensen" />
            </div>
            <div className="flex flex-col gap-2">
              <Label htmlFor="profile-email">E-mail</Label>
              <Input id="profile-email" type="email" defaultValue="mette@bureau.dk" />
            </div>
          </CardContent>
        </Card>

        <Card className="max-w-2xl">
          <CardHeader>
            <CardTitle>Bureau</CardTitle>
            <CardDescription>Bruges på fakturaer og i rapporter.</CardDescription>
          </CardHeader>
          <CardContent className="grid gap-4 sm:grid-cols-2">
            <div className="flex flex-col gap-2">
              <Label htmlFor="agency-name">Bureauets navn</Label>
              <Input id="agency-name" defaultValue="Lind & Co. Kommunikation" />
            </div>
            <div className="flex flex-col gap-2">
              <Label htmlFor="weekly-hours">Normal arbejdstid pr. uge</Label>
              <Input id="weekly-hours" type="number" min={0} max={60} defaultValue={37} />
            </div>
          </CardContent>
        </Card>

        <Card className="max-w-2xl">
          <CardHeader>
            <CardTitle>Notifikationer</CardTitle>
            <CardDescription>Vælg hvad du vil have besked om.</CardDescription>
          </CardHeader>
          <CardContent className="flex flex-col gap-4">
            {notifications.map((item) => (
              <div key={item.id} className="flex items-center justify-between gap-4">
                <Label htmlFor={item.id} className="text-base font-normal">
                  {item.label}
                </Label>
                <Switch id={item.id} defaultChecked={item.defaultChecked} />
              </div>
            ))}
          </CardContent>
          <CardFooter className="justify-end gap-2">
            <Button variant="outline">Annuller</Button>
            <Button>Gem ændringer</Button>
          </CardFooter>
        </Card>
      </main>
    </div>
  );
}
