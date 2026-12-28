import { AppSidebar } from "@/components/app-sidebar";
import { type Job, JobsTable } from "@/components/jobs-table";
import { StatCard } from "@/components/stat-card";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";

const jobs: Job[] = [
  { id: "1", name: "Ny hjemmeside", client: "Havnegade Bryggeri", hours: 84, budget: 120000, status: "Aktiv" },
  { id: "2", name: "Efterårskampagne", client: "Solbakken Friskole", hours: 46, budget: 60000, status: "Aktiv" },
  { id: "3", name: "Årsrapport 2026", client: "Nordlys Bolig", hours: 152, budget: 140000, status: "Over budget" },
  { id: "4", name: "Brandopdatering", client: "Lyngby Tandpleje", hours: 31, budget: 45000, status: "På pause" },
  { id: "5", name: "Sociale medier, Q3", client: "Kastanjevej Kro", hours: 58, budget: 58000, status: "Afsluttet" },
  { id: "6", name: "Udstillingskatalog", client: "Mørkhøj Museum", hours: 27, budget: 50000, status: "Aktiv" },
];

export default function DashboardPage() {
  const activeJobs = jobs.filter((job) => job.status === "Aktiv" || job.status === "Over budget");
  const finishedJobs = jobs.filter((job) => job.status === "Afsluttet");

  return (
    <div className="flex min-h-screen flex-1 flex-col md:flex-row">
      <AppSidebar current="Oversigt" />

      <main className="flex flex-1 flex-col gap-6 p-4 md:p-8">
        <header className="flex flex-col gap-1">
          <h1 className="text-2xl font-semibold tracking-tight">Oversigt</h1>
          <p className="text-base text-muted-foreground">Uge 42, 2026. Tal for hele bureauet.</p>
        </header>

        <section className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
          <StatCard label="Timer i denne uge" value="142,5 t" detail="Registreret af 9 medarbejdere" />
          <StatCard label="Fakturerbare timer" value="118 t" detail="83 % af de registrerede timer" />
          <StatCard label="Budget brugt" value="64 %" detail="Over alle aktive jobs" />
          <StatCard label="Aktive jobs" value="4" detail="1 job er over budget" />
        </section>

        <Card>
          <CardHeader>
            <CardTitle>Jobs</CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-4">
            <Tabs defaultValue="alle">
              <TabsList>
                <TabsTrigger value="alle">Alle ({jobs.length})</TabsTrigger>
                <TabsTrigger value="aktive">Aktive ({activeJobs.length})</TabsTrigger>
                <TabsTrigger value="afsluttede">Afsluttede ({finishedJobs.length})</TabsTrigger>
              </TabsList>
              <TabsContent value="alle" className="pt-4">
                <JobsTable jobs={jobs} />
              </TabsContent>
              <TabsContent value="aktive" className="pt-4">
                <JobsTable jobs={activeJobs} />
              </TabsContent>
              <TabsContent value="afsluttede" className="pt-4">
                <JobsTable jobs={finishedJobs} />
              </TabsContent>
            </Tabs>
          </CardContent>
        </Card>
      </main>
    </div>
  );
}
