using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BabyTabs.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class RenameTrackLeapsToTrackDevelopment : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.RenameColumn(
                name: "TrackLeaps",
                table: "Households",
                newName: "TrackDevelopment");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.RenameColumn(
                name: "TrackDevelopment",
                table: "Households",
                newName: "TrackLeaps");
        }
    }
}
